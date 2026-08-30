main :: () {
    exit_code: int = 0;
    defer {
        #if DEBUG_MEMORY report_memory_leaks();
        if exit_code != 0 exit(cast(s32) exit_code);
    }

    print("\n--- Pulsar Test262 Runner ---\n\n");

    assert_javascript, assert_success := read_entire_file("modules/JavaScript/test262/harness/assert.js", log_errors = false);
    defer free(assert_javascript);
    sta_javascript, sta_success       := read_entire_file("modules/JavaScript/test262/harness/sta.js", log_errors = false);
    defer free(sta_javascript);
    done_javascript, done_success     := read_entire_file("modules/JavaScript/test262/harness/doneprintHandle.js", log_errors = false);
    defer free(done_javascript);

    if !assert_success || !sta_success || !done_success {
        print("Error: The test262 submodule is not checked out.\n");
        print("Please run 'git submodule update --init' in the root directory.\n");
        exit_code = 1;
        return;
    }

    harness_code_global = sprint("%\n%\n%\nvar $262 = { createRealm: function() { var r = new Realm(); return { global: r.import('globalThis') }; }, detachArrayBuffer: __detachArrayBuffer__ };\n", assert_javascript, sta_javascript, done_javascript);
    defer free(harness_code_global);

    arguments := get_command_line_arguments();
    defer array_free(arguments);
    for argument_index: 1..arguments.count-1 {
        if arguments[argument_index] == "--full" {
            full_run = true;
        } else {
            filter_global = arguments[argument_index];
            while filter_global.count > 0 && filter_global[filter_global.count - 1] == #char "/" {
                filter_global.count -= 1;
            }
            print("Using filter: %\n", filter_global);
        }
    }

    test_dir := "modules/JavaScript/test262/test";
    if filter_global.count > 0 {
        candidate := tprint("%/%", test_dir, filter_global);
        if file_exists(candidate) || is_directory(candidate) {
            test_dir = candidate;
        } else if file_exists(filter_global) || is_directory(filter_global) {
            test_dir = filter_global;
        }
    }

    print("Collecting test files...\n");

    if is_directory(test_dir) {
        visit_files(test_dir, true, null, visitor, visit_files=true, visit_directories=true);
    } else if file_exists(test_dir) {
        test_file := Test_File.{ copy_string(test_dir), copy_string(path_filename(test_dir)), get_category_rank(test_dir) };
        array_add(*test_files, test_file);
    }

    print("Sorting % test files...\n", test_files.count);
    Sort.quick_sort(test_files, compare_test_files);

    print("Starting test execution...\n");

    for file: test_files {
        reset_temporary_storage();

        if is_test_skipped(file.full_name) {
            print("SKIP: %\n", file.short_name);
            total_skipped += 1;
            continue;
        }

        test_success := run_test(file.full_name, file.short_name);
        if !test_success && !full_run {
            exit_code = 1;
            break;
        }
    }

    for test_files {
        free(it.full_name.data);
        free(it.short_name.data);
    }
    array_free(test_files);

    print("\n--- Test Summary ---\n");
    print("Passed:  %\n", total_passed);
    print("Failed:  %\n", total_failed);
    print("Skipped: %\n", total_skipped);
    total := total_passed + total_failed + total_skipped;
    print("Total:   %\n", total);

    if full_run && filter_global == "" {
        update_readme_coverage(total_passed, total_failed, total_skipped, total);
    }

    if total_failed > 0 {
        exit_code = 1;
    } else if exit_code == 0 {
        print("\nAll tests passed!\n");
    }
}

#scope_file

get_top_category :: (path: string) -> string {
    marker_forward_slash  := "test262/test/";
    marker_backward_slash := "test262\\test\\";

    marker_index  := find_index_from_left(path, marker_forward_slash);
    marker_length := marker_forward_slash.count;
    if marker_index == -1 {
        marker_index  = find_index_from_left(path, marker_backward_slash);
        marker_length = marker_backward_slash.count;
    }

    substring := path;
    if marker_index != -1 {
        substring.data  += marker_index + marker_length;
        substring.count -= marker_index + marker_length;
    }

    forward_slash_index  := find_index_from_left(substring, #char "/");
    backward_slash_index := find_index_from_left(substring, #char "\\");
    first_separator      := -1;
    if forward_slash_index != -1 && backward_slash_index != -1 {
        first_separator = min(forward_slash_index, backward_slash_index);
    } else if forward_slash_index != -1 {
        first_separator = forward_slash_index;
    } else {
        first_separator = backward_slash_index;
    }

    if first_separator != -1 {
        substring.count = first_separator;
    }

    return substring;
}

get_category_rank :: (path: string) -> int {
    top := get_top_category(path);
    if top == "language"  return 1;
    if top == "built-ins" return 2;
    if top == "annexB"    return 3;
    if top == "intl402"   return 4;
    if top == "staging"   return 5;
    return 100;
}

compare_test_files :: (file_a: Test_File, file_b: Test_File) -> s64 {
    if file_a.category_rank != file_b.category_rank return file_a.category_rank - file_b.category_rank;
    return Sort.compare_strings(file_a.full_name, file_b.full_name);
}

is_test_skipped :: (full_name: string) -> bool {
    for SKIPPED_TESTS {
        if contains(full_name, it) || contains(path_filename(full_name), it) return true;
    }
    return false;
}

visitor :: (info: *File_Visit_Info, user_data: *void) {
    state := get_temporary_storage_mark();
    defer set_temporary_storage_mark(state);

    if info.is_directory return;
    if !ends_with(info.short_name, ".js") return;

    if contains(info.full_name, "harness") return;

    if filter_global.count > 0 && !contains(info.full_name, filter_global) return;

    test_file := Test_File.{ copy_string(info.full_name), copy_string(info.short_name), get_category_rank(info.full_name) };
    array_add(*test_files, test_file);
}

run_test :: (full_name: string, short_name: string) -> bool {
    state := get_temporary_storage_mark();
    defer set_temporary_storage_mark(state);

    test_code, success := read_entire_file(full_name);
    defer free(test_code);
    if !success {
        print("Failed to read test: %\n", full_name);
        return false;
    }

    expected_to_fail := contains(test_code, "negative:");

    includes_code: String_Builder;
    init_string_builder(*includes_code);
    defer free_buffers(*includes_code);

    is_only_strict := false;
    is_raw := false;
    header_start := find_index_from_left(test_code, "/*---");
    header_end   := find_index_from_left(test_code, "---*/");
    if header_start >= 0 && header_end > header_start {
        header := slice(test_code, header_start, header_end - header_start);
        is_raw = contains(header, "raw");
        is_only_strict = contains(header, "onlyStrict");
        includes_index := find_index_from_left(header, "includes: [");
        if includes_index >= 0 {
            start := includes_index + 11;
            end := find_index_from_left(header, "]", start);
            if end > start {
                includes_string_raw := slice(header, start, end - start);
                includes := split(includes_string_raw, ",");
                defer array_free(includes);
                for includes {
                    include_file := trim(it);
                    if include_file.count > 0 {
                        path := tprint("%/harness/%", "modules/JavaScript/test262", include_file);
                        include_content, success := read_entire_file(path);
                        if success {
                            defer free(include_content);
                            append(*includes_code, include_content);
                            append(*includes_code, "\n");
                        }
                    }
                }
            }
        }
    }

    includes_string := builder_to_string(*includes_code);
    defer free(includes_string);
    strict_prefix := ifx is_only_strict then "\"use strict\";\n" else "";
    full_code: string;
    if is_raw {
        full_code = test_code;
    } else if starts_with(test_code, "#!") {
        first_line_end := find_index_from_left(test_code, "\n");
        if first_line_end >= 0 {
            hashbang_line := slice(test_code, 0, first_line_end + 1);
            rest_of_test  := slice(test_code, first_line_end + 1, test_code.count - first_line_end - 1);
            full_code = tprint("%1%2%3\n%4\n%5\n", hashbang_line, strict_prefix, harness_code_global, includes_string, rest_of_test);
        } else {
            full_code = tprint("%1%2\n%3\n%4\n", strict_prefix, harness_code_global, includes_string, test_code);
        }
    } else {
        full_code = tprint("%1%2\n%3\n%4\n", strict_prefix, harness_code_global, includes_string, test_code);
    }
    print("RUN: %\n", full_name);
    vm := run(full_code, permissions = 0, silence_console_output = true);
    defer {
        if vm.program deinit(vm.program);
        deinit(vm);
    }

    if expected_to_fail {
        if !vm.has_exception {
            print("FAIL: % (Expected an error but got none)\n", full_name);
            if !full_run write_entire_file("debug_test262.js", full_code);
            total_failed += 1;
            return false;
        }
    } else {
        if vm.has_exception {
            print("FAIL: %\n", full_name);
            if !full_run write_entire_file("debug_test262.js", full_code);

            name := "Error";
            message := "";
            if vm.exception.type == .OBJECT && vm.exception.object {
                found_name, name_value := lookup_property(vm, vm.exception.object, "name");
                found_message, message_value := lookup_property(vm, vm.exception.object, "message");
                if found_name && name_value.type == .STRING then name = name_value.s;
                if found_message && message_value.type == .STRING then message = message_value.s;
            } else if vm.exception.type == .STRING {
                message = vm.exception.s;
            }
            print("Uncaught exception: %: %\n", name, message);
            print("\n");

            if vm.has_stack_trace {
                print("%\n", vm.stack_trace);
            }
            total_failed += 1;
            return false;
        }
    }

    print("PASS: %\n", short_name);
    total_passed += 1;
    return true;
}

update_readme_coverage :: (passed: int, failed: int, skipped: int, total: int) {
    readme, success := read_entire_file("README.md");
    if !success {
        print("Failed to read README.md to update coverage.\n");
        return;
    }

    start_index := find_index_from_left(readme, "## Test 262 Coverage");
    if start_index == -1 {
        print("Could not find '## Test 262 Coverage' in README.md\n");
        return;
    }

    end_index := find_index_from_left(readme, "## ", start_index + 1);
    if end_index == -1 {
        end_index = readme.count;
    }

    passed_percentage  := ifx total > 0 then floor(passed * 100.0 / total + 0.5) else 0;
    failed_percentage  := ifx total > 0 then floor(failed * 100.0 / total + 0.5) else 0;
    skipped_percentage := ifx total > 0 then floor(skipped * 100.0 / total + 0.5) else 0;

    table := tprint("## Test 262 Coverage\n\n| Status | Count | Percentage |\n|---|---|---|\n| Passed | % | %% |\n| Failed | % | %% |\n| Skipped | % | %% |\n| **Total** | **%** | **100%** |\n\n",
        passed, passed_percentage, "%",
        failed, failed_percentage, "%",
        skipped, skipped_percentage, "%",
        total, "%");

    readme_prefix := readme;
    readme_prefix.count = start_index;

    readme_suffix := readme;
    readme_suffix.data += end_index;
    readme_suffix.count -= end_index;

    builder: String_Builder;
    append(*builder, readme_prefix);
    append(*builder, table);
    append(*builder, readme_suffix);

    new_readme := builder_to_string(*builder);
    write_entire_file("README.md", new_readme);
}

Test_File :: struct { full_name: string; short_name: string; category_rank: int; }

SKIPPED_TESTS :: string.[
    "built-ins/AbstractModuleSource",

    // These tests rely on testIntl.js which defines a complex regex
    // containing backreferences (\1) and negative lookaheads (?!).
    // The 'Uniform' NFA-based regex engine does not support these
    // backtracking-dependent features, so the tests fail to compile the regex.
    "intl402/constructors-taint-Object-prototype-2",
    "intl402/constructors-taint-Object-prototype",
    "intl402/default-locale-is-canonicalized",
    "intl402/language-tags-canonicalized",
    "intl402/language-tags-invalid",

    // These tests expect full BCP-47 language tag validation and RangeError throwing,
    // which our basic Intl stubs currently do not implement.
    "intl402/language-tags-with-underscore",

    // Uniform explicitly does not support [\b] (backspace escape inside character class)
    "built-ins/RegExp/S15.10.2.13_A3_T4",

    // Uniform (NFA-based) does not support zero-width lookaround assertions ((?!), (?=), etc.)
    "built-ins/RegExp/S15.10.2.8_A1",
    "built-ins/RegExp/S15.10.2.8_A2",
    "built-ins/RegExp/S15.10.2.13_A1_T3",
    "built-ins/RegExp/S15.10.2.13_A1_T4",
    "built-ins/RegExp/S15.10.2.13_A1_T5",
    "built-ins/RegExp/lookBehind",

    // Relies on ECMAScript RepeatMatcher backtracking semantics for nullable quantifiers
    "built-ins/RegExp/nullable-quantifier",

    // Tests all 65536 code unit escapes in regexes, triggering Uniform internal bugs on unclosed \p/\P
    "language/literals/regexp/S7.8.5_A1.4_T2",
    "language/literals/regexp/S7.8.5_A2.4_T2",

    // Uniform does not clear inner capture groups on repeated quantified group iterations
    "built-ins/RegExp/S15.10.2.5_A1_T4",

    // Uniform (NFA-based) does not support backreferences (\1)
    "built-ins/RegExp/S15.10.2.5_A1_T5",
    "built-ins/RegExp/S15.10.2.11_A1",

    // Uniform's \s / \S character class uses standard ASCII Perl whitespace ([ \t\r\n\f]),
    // omitting Unicode whitespace and vertical tab (\v, 0x0B) defined by ECMAScript WhiteSpace.
    "built-ins/RegExp/character-class-escape-non-whitespace",

    // Sputnik stress test executing eval() for all 65536 Unicode code units
    "language/comments/S7.4_A5",
    "language/literals/regexp/S7.8.5",

    // Sputnik stress test executing 1,048,576 4-byte UTF-8 string allocations and decodings
    "_A2.5_T1",

    // Relies on dynamic object environment records with Proxy `has` trap inside `with` statement
    "language/destructuring/binding/keyed-destructuring-property-reference-target-evaluation-order-with-bindings",

    // Relies on resizable-arraybuffer feature (RAB out-of-bounds checks during typed array iterator destructuring)
    "language/destructuring/binding/typedarray-backed-by-resizable-buffer",
];

harness_code_global: string;
filter_global:       string;
full_run:            bool;
total_passed:        int;
total_failed:        int;
total_skipped:       int;
test_files:          [..] Test_File;

#import "Basic" () (MEMORY_DEBUGGER = DEBUG_MEMORY, TEMP_ALLOCATOR_OVERWRITE_MEMORY = false);
#import "File";
#import "File_Utilities";
#import "String";
#import "Math";
Sort :: #import "Sort";

#import,file "module.jai";
Uniform :: #import,dir "../Uniform";
#if OS == .LINUX {
    #import "Curl" () (LINUX_USE_SYSTEM_LIBRARY = true);
}
