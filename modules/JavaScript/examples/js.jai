main :: () {
    #if DEBUG_MEMORY defer report_memory_leaks();

    arguments := get_command_line_arguments();
    if arguments.count < 2 return;

    defer array_reset(*arguments);

    dump_bytecode  := false;
    profile        := false;
    optimize       := true;
    file_path      := "";
    net_permission := false;

    for argument_index: 1..arguments.count-1 {
        if arguments[argument_index] == "-dump" {
            dump_bytecode = true;
        } else if arguments[argument_index] == "-profile" {
            profile = true;
        } else if arguments[argument_index] == "-no-opt" {
            optimize = false;
        } else if arguments[argument_index] == "-net" {
            net_permission = true;
        } else {
            file_path = arguments[argument_index];
        }
    }

    if file_path == "" return;

    code, success := read_entire_file(file_path,, temp);
    if !success return;

    error, error_message, tokens := tokenize(code,, temp);
    if error {
        log_error(error_message);
        exit(1);
    }

    abstract_syntax_tree := build_ast(code, tokens,, temp);

    if optimize optimize_ast(abstract_syntax_tree);

    bytecode := generate_bytecode(abstract_syntax_tree);

    if optimize optimize_bytecode(bytecode);

    if dump_bytecode {
        print(bytecode);
    }

    vm := run_bytecode(bytecode, profile, permissions = .NETWORK);

    if profile {
        print("\nProfiling results:\n");

        total_instructions := 0;
        for instruction_index: 0..255 total_instructions += vm.profiler.instruction_counts[instruction_index];

        print("Total instructions: %\n", total_instructions);
        print("\n% % %\n", pad_string("Instruction", 20), pad_string("Count", 15), pad_string("Percent", 10));

        entries: [..] Profile_Entry;
        defer array_free(entries);

        for instruction_index: 0..255 {
            if vm.profiler.instruction_counts[instruction_index] > 0 {
                entry: Profile_Entry;
                entry.op_code = cast(Op_Code) instruction_index;
                entry.count   = vm.profiler.instruction_counts[instruction_index];
                entry.percent = (cast(float64) entry.count / cast(float64) total_instructions) * 100.0;
                array_add(*entries, entry);
            }
        }

        for outer_index: 0..entries.count-1 {
            for inner_index: outer_index+1..entries.count-1 {
                if entries[inner_index].count > entries[outer_index].count {
                    temporary_entry := entries[outer_index];
                    entries[outer_index] = entries[inner_index];
                    entries[inner_index] = temporary_entry;
                }
            }
        }

        for entries {
            op_code_string := pad_string(tprint("%", it.op_code), 20);
            count_string   := pad_string(tprint("%", it.count), 15);
            percent_string := pad_string(tprint("%", formatFloat(it.percent, trailing_width=2)), 10);

            print("% % %\n", op_code_string, count_string, percent_string);
        }
    }

    if vm.has_exception {
        print("Uncaught exception: ");
        print(vm, .{}, .[vm.exception]);
        exit(1);
    }

    reset_temporary_storage();

    deinit(bytecode);
    deinit(vm);
}

DEBUG_MEMORY :: false;

#scope_file

pad_string :: (input_string: string, width: int) -> string {
    if input_string.count >= width return input_string;

    result_string := tprint("%", input_string);
    while result_string.count < width {
        result_string = tprint("% ", result_string);
    }
    return result_string;
}

Profile_Entry :: struct {
    op_code: Op_Code;
    count:   int;
    percent: float64;
}

#import "Basic" () (MEMORY_DEBUGGER = DEBUG_MEMORY, TEMP_ALLOCATOR_OVERWRITE_MEMORY = false);
#import "File";
#import "String";
#import,file "../module.jai";
#if OS == .LINUX {
    #import "Curl" () (LINUX_USE_SYSTEM_LIBRARY = true);
}
