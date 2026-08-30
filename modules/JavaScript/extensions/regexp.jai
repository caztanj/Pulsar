init_vm_regexp :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "RegExp", regexp_constructor, *vm.regexp_prototype, length = 2.0);
    if !object return;

    add_instance_method(vm, prototype, "test", regexp_test);
    add_instance_method(vm, prototype, "exec", regexp_exec);
    add_instance_method(vm, prototype, "global__getter__",      regexp_global_getter);
    add_instance_method(vm, prototype, "ignoreCase__getter__",  regexp_ignore_case_getter);
    add_instance_method(vm, prototype, "multiline__getter__",   regexp_multiline_getter);
    add_instance_method(vm, prototype, "dotAll__getter__",      regexp_dot_all_getter);
    add_instance_method(vm, prototype, "unicode__getter__",     regexp_unicode_getter);
    add_instance_method(vm, prototype, "unicodeSets__getter__", regexp_unicode_sets_getter);
    add_instance_method(vm, prototype, "sticky__getter__",      regexp_sticky_getter);
    add_instance_method(vm, prototype, "hasIndices__getter__",  regexp_has_indices_getter);
    add_instance_method(vm, prototype, "source__getter__",      regexp_source_getter);
    add_instance_method(vm, prototype, "flags__getter__",       regexp_flags_getter);
}

is_regexp :: (vm: *Vm, argument: Value) -> bool {
    if argument.type != .OBJECT || !argument.object return false;

    found_match, matcher := lookup_property(vm, argument.object, "@@Symbol.match");
    if vm.has_exception return false;

    if found_match && matcher.type != .UNDEFINED {
        return is_truthy(matcher);
    }

    return argument.object.kind == .REGEXP;
}

is_braced_quantifier :: (pattern: string, index: int) -> is_quant: bool, len: int, min_val: int, max_val: int, has_error: bool {
    if index >= pattern.count || pattern[index] != #char "{" return false, 0, 0, 0, false;
    j := index + 1;
    if j >= pattern.count || !(pattern[j] >= #char "0" && pattern[j] <= #char "9") return false, 0, 0, 0, false;

    min_val := 0;
    while j < pattern.count && pattern[j] >= #char "0" && pattern[j] <= #char "9" {
        min_val = min_val * 10 + (pattern[j] - #char "0");
        j += 1;
    }

    if j < pattern.count && pattern[j] == #char "}" {
        len := (j + 1) - index;
        return true, len, min_val, min_val, false;
    }

    if j < pattern.count && pattern[j] == #char "," {
        j += 1;
        if j < pattern.count && pattern[j] == #char "}" {
            len := (j + 1) - index;
            return true, len, min_val, -1, false;
        }
        if j < pattern.count && pattern[j] >= #char "0" && pattern[j] <= #char "9" {
            max_val := 0;
            while j < pattern.count && pattern[j] >= #char "0" && pattern[j] <= #char "9" {
                max_val = max_val * 10 + (pattern[j] - #char "0");
                j += 1;
            }
            if j < pattern.count && pattern[j] == #char "}" {
                len := (j + 1) - index;
                has_error := (min_val > max_val);
                return true, len, min_val, max_val, has_error;
            }
        }
    }

    return false, 0, 0, 0, false;
}

validate_regexp_pattern_and_flags :: (vm: *Vm, pattern: string, flags: string) -> bool {
    valid_flags := "gimsuyvd";
    for i: 0..flags.count-1 {
        c := flags[i];
        found := false;
        for j: 0..valid_flags.count-1 {
            if valid_flags[j] == c { found = true; break; }
        }
        if !found {
            throw_exception(vm, tprint("SyntaxError: Invalid regular expression flags: %", flags));
            return false;
        }
        for j: i+1..flags.count-1 {
            if flags[j] == c {
                throw_exception(vm, tprint("SyntaxError: Duplicate regular expression flag: %", flags));
                return false;
            }
        }
    }

    is_unicode := false;
    for 0..flags.count-1 if flags[it] == #char "u" || flags[it] == #char "v" { is_unicode = true; break; }

    // Validate modifier groups (?ims-ims:...)
    {
        in_class := false;
        i := 0;
        while i < pattern.count {
            if pattern[i] == #char "\\" {
                i += 2;
                continue;
            }
            if pattern[i] == #char "[" && !in_class {
                in_class = true;
                i += 1;
                continue;
            }
            if pattern[i] == #char "]" && in_class {
                in_class = false;
                i += 1;
                continue;
            }
            if in_class {
                i += 1;
                continue;
            }

            if pattern[i] == #char "(" && i + 1 < pattern.count && pattern[i + 1] == #char "?" {
                j := i + 2;
                if j < pattern.count {
                    c := pattern[j];
                    if c == #char "=" || c == #char "!" || c == #char ":" || c == #char "<" {
                        i += 2;
                        continue;
                    }
                    add_flags_start := j;
                    while j < pattern.count && pattern[j] != #char "-" && pattern[j] != #char ":" && pattern[j] != #char ")" {
                        j += 1;
                    }
                    add_flags := slice(pattern, add_flags_start, j - add_flags_start);

                    has_remove := false;
                    remove_flags := "";
                    if j < pattern.count && pattern[j] == #char "-" {
                        has_remove = true;
                        j += 1;
                        remove_flags_start := j;
                        while j < pattern.count && pattern[j] != #char ":" && pattern[j] != #char ")" {
                            j += 1;
                        }
                        remove_flags = slice(pattern, remove_flags_start, j - remove_flags_start);
                    }

                    if j >= pattern.count || pattern[j] != #char ":" {
                        throw_exception(vm, "SyntaxError: Invalid modifier group syntax in regular expression");
                        return false;
                    }

                    if has_remove && add_flags.count == 0 && remove_flags.count == 0 {
                        throw_exception(vm, "SyntaxError: Invalid modifier group (?-:...) with both add and remove empty");
                        return false;
                    }

                    for a_idx: 0..add_flags.count-1 {
                        fc := add_flags[a_idx];
                        if fc != #char "i" && fc != #char "m" && fc != #char "s" {
                            throw_exception(vm, "SyntaxError: Invalid modifier flag in regular expression");
                            return false;
                        }
                        for a_idx2: a_idx+1..add_flags.count-1 {
                            if add_flags[a_idx2] == fc {
                                throw_exception(vm, "SyntaxError: Duplicate modifier flag in regular expression");
                                return false;
                            }
                        }
                    }

                    if has_remove {
                        for r_idx: 0..remove_flags.count-1 {
                            fc := remove_flags[r_idx];
                            if fc != #char "i" && fc != #char "m" && fc != #char "s" {
                                throw_exception(vm, "SyntaxError: Invalid modifier flag in regular expression");
                                return false;
                            }
                            for r_idx2: r_idx+1..remove_flags.count-1 {
                                if remove_flags[r_idx2] == fc {
                                    throw_exception(vm, "SyntaxError: Duplicate modifier flag in regular expression");
                                    return false;
                                }
                            }
                            for a_idx: 0..add_flags.count-1 {
                                if add_flags[a_idx] == fc {
                                    throw_exception(vm, "SyntaxError: Modifier flag cannot be both added and removed in regular expression");
                                    return false;
                                }
                            }
                        }
                    }

                    i = j + 1;
                    continue;
                }
            }

            i += 1;
        }
    }

    // Validate quantifiers
    {
        in_class := false;
        can_quantify := false;
        is_quantified := false;
        i := 0;
        while i < pattern.count {
            if pattern[i] == #char "\\" {
                i += 2;
                if !in_class {
                    can_quantify = true;
                    is_quantified = false;
                }
                continue;
            }

            if pattern[i] == #char "[" && !in_class {
                in_class = true;
                i += 1;
                continue;
            }

            if pattern[i] == #char "]" && in_class {
                in_class = false;
                can_quantify = true;
                is_quantified = false;
                i += 1;
                continue;
            }

            if in_class {
                i += 1;
                continue;
            }

            if pattern[i] == #char "(" {
                if i + 1 < pattern.count && pattern[i + 1] == #char "?" {
                    i += 2;
                } else {
                    i += 1;
                }
                can_quantify = false;
                is_quantified = false;
                continue;
            }

            if pattern[i] == #char ")" {
                can_quantify = true;
                is_quantified = false;
                i += 1;
                continue;
            }

            if pattern[i] == #char "|" {
                can_quantify = false;
                is_quantified = false;
                i += 1;
                continue;
            }

            if pattern[i] == #char "*" || pattern[i] == #char "+" {
                if !can_quantify {
                    throw_exception(vm, tprint("SyntaxError: Invalid regular expression quantifier '%' without target", pattern[i]));
                    return false;
                }
                i += 1;
                if i < pattern.count && pattern[i] == #char "?" i += 1;
                can_quantify = false;
                is_quantified = true;
                continue;
            }

            if pattern[i] == #char "?" {
                if !can_quantify {
                    throw_exception(vm, "SyntaxError: Invalid regular expression quantifier '?' without target");
                    return false;
                }
                i += 1;
                if i < pattern.count && pattern[i] == #char "?" i += 1;
                can_quantify = false;
                is_quantified = true;
                continue;
            }

            if pattern[i] == #char "{" {
                is_quant, qlen, min_v, max_v, err := is_braced_quantifier(pattern, i);
                if is_quant {
                    if err {
                        throw_exception(vm, "SyntaxError: Invalid regular expression quantifier: numbers out of order in {}");
                        return false;
                    }
                    if !can_quantify {
                        throw_exception(vm, "SyntaxError: Invalid regular expression quantifier '{}' without target");
                        return false;
                    }
                    i += qlen;
                    if i < pattern.count && pattern[i] == #char "?" i += 1;
                    can_quantify = false;
                    is_quantified = true;
                    continue;
                } else {
                    if is_unicode {
                        throw_exception(vm, "SyntaxError: Incomplete quantifier or unescaped '{' in unicode regular expression");
                        return false;
                    }
                    can_quantify = true;
                    is_quantified = false;
                    i += 1;
                    continue;
                }
            }

            can_quantify = true;
            is_quantified = false;
            i += 1;
        }
    }

parse_unicode_class_atom :: (pattern: string, i: int) -> is_atom: bool, is_class_escape: bool, next_i: int {
    if i >= pattern.count || pattern[i] == #char "]" return false, false, i;

    if pattern[i] == #char "\\" {
        if i + 1 >= pattern.count return false, false, i;
        c := pattern[i + 1];
        if c == #char "d" || c == #char "D" || c == #char "s" || c == #char "S" || c == #char "w" || c == #char "W" {
            return true, true, i + 2;
        }
        if c == #char "p" || c == #char "P" {
            j := i + 2;
            if j < pattern.count && pattern[j] == #char "{" {
                while j < pattern.count && pattern[j] != #char "}" j += 1;
                if j < pattern.count j += 1;
            }
            return true, true, j;
        }
        if c == #char "u" && i + 2 < pattern.count && pattern[i + 2] == #char "{" {
            j := i + 3;
            while j < pattern.count && pattern[j] != #char "}" j += 1;
            if j < pattern.count j += 1;
            return true, false, j;
        }
        if c == #char "u" {
            return true, false, min(i + 6, pattern.count);
        }
        if c == #char "x" {
            return true, false, min(i + 4, pattern.count);
        }
        if c == #char "c" {
            return true, false, min(i + 3, pattern.count);
        }
        return true, false, i + 2;
    }

    return true, false, i + 1;
}

    if is_unicode {
        // Validate character class ranges
        {
            i := 0;
            while i < pattern.count {
                if pattern[i] == #char "\\" {
                    i += 2;
                    continue;
                }
                if pattern[i] == #char "[" {
                    i += 1;
                    if i < pattern.count && pattern[i] == #char "^" i += 1;

                    has_prev_atom := false;
                    prev_is_class_escape := false;

                    while i < pattern.count && pattern[i] != #char "]" {
                        if pattern[i] == #char "-" && has_prev_atom {
                            is_atom, next_is_class_esc, after_atom_i := parse_unicode_class_atom(pattern, i + 1);
                            if is_atom {
                                if prev_is_class_escape || next_is_class_esc {
                                    throw_exception(vm, "SyntaxError: Invalid regular expression: Character class escape not allowed in range in unicode regular expression");
                                    return false;
                                }
                                i = after_atom_i;
                                has_prev_atom = false;
                                prev_is_class_escape = false;
                                continue;
                            }
                        }

                        is_atom, is_class_esc, next_i := parse_unicode_class_atom(pattern, i);
                        if !is_atom break;
                        i = next_i;
                        has_prev_atom = true;
                        prev_is_class_escape = is_class_esc;
                    }

                    if i < pattern.count && pattern[i] == #char "]" {
                        i += 1;
                    }
                    continue;
                }
                i += 1;
            }
        }

        capture_groups := 0;
        in_class := false;
        i := 0;
        while i < pattern.count {
            if pattern[i] == #char "\\" {
                i += 2;
                continue;
            }
            if pattern[i] == #char "[" && !in_class {
                in_class = true;
                i += 1;
                continue;
            }
            if pattern[i] == #char "]" && in_class {
                in_class = false;
                i += 1;
                continue;
            }
            if !in_class && pattern[i] == #char "(" {
                if i + 1 < pattern.count && pattern[i + 1] == #char "?" {
                    if i + 2 < pattern.count && pattern[i + 2] == #char "<" {
                        if i + 3 < pattern.count && pattern[i + 3] != #char "=" && pattern[i + 3] != #char "!" {
                            capture_groups += 1;
                        }
                    }
                } else {
                    capture_groups += 1;
                }
            }
            i += 1;
        }

        in_class = false;
        i = 0;
        while i < pattern.count {
            if pattern[i] == #char "\\" {
                if i + 1 >= pattern.count {
                    throw_exception(vm, "SyntaxError: Incomplete escape sequence in regular expression");
                    return false;
                }
                next_c := pattern[i + 1];
                if next_c == #char "0" {
                    if i + 2 < pattern.count && pattern[i + 2] >= #char "0" && pattern[i + 2] <= #char "9" {
                        throw_exception(vm, tprint("SyntaxError: Invalid octal escape '\\0%' in unicode regular expression", pattern[i + 2]));
                        return false;
                    }
                    i += 2;
                    continue;
                } else if next_c >= #char "1" && next_c <= #char "9" {
                    if in_class {
                        throw_exception(vm, "SyntaxError: Invalid decimal escape in character class in unicode regular expression");
                        return false;
                    }
                    num := 0;
                    j := i + 1;
                    while j < pattern.count && pattern[j] >= #char "0" && pattern[j] <= #char "9" {
                        num = num * 10 + (pattern[j] - #char "0");
                        j += 1;
                    }
                    if num > capture_groups {
                        throw_exception(vm, tprint("SyntaxError: Invalid backreference \\% in unicode regular expression", num));
                        return false;
                    }
                    i = j;
                    continue;
                } else if next_c == #char "c" {
                    if i + 2 >= pattern.count {
                        throw_exception(vm, "SyntaxError: \\c must be followed by a control letter in unicode regular expression");
                        return false;
                    }
                    ctrl := pattern[i + 2];
                    if !((ctrl >= #char "a" && ctrl <= #char "z") || (ctrl >= #char "A" && ctrl <= #char "Z")) {
                        throw_exception(vm, tprint("SyntaxError: Invalid control letter '\\c%' in unicode regular expression", ctrl));
                        return false;
                    }
                    i += 3;
                    continue;
                }
                i += 2;
                continue;
            }

            if pattern[i] == #char "[" && !in_class {
                in_class = true;
            } else if pattern[i] == #char "]" && in_class {
                in_class = false;
            }
            i += 1;
        }
    }

    if !validate_named_capture_groups(vm, pattern) {
        return false;
    }

    return true;
}

Group_Scope :: struct {
    current_alt_names: [..] string;
    all_alt_names:     [..] string;
}

validate_named_capture_groups :: (vm: *Vm, pattern: string) -> bool {
    scopes: [..] Group_Scope;
    scopes.allocator = temp;
    
    initial_scope: Group_Scope;
    initial_scope.current_alt_names.allocator = temp;
    initial_scope.all_alt_names.allocator = temp;
    array_add(*scopes, initial_scope);

    in_class := false;
    i := 0;
    while i < pattern.count {
        if pattern[i] == #char "\\" {
            i += 2;
            continue;
        }

        if pattern[i] == #char "[" && !in_class {
            in_class = true;
            i += 1;
            continue;
        }
        if pattern[i] == #char "]" && in_class {
            in_class = false;
            i += 1;
            continue;
        }
        if in_class {
            i += 1;
            continue;
        }

        if pattern[i] == #char "(" {
            if i + 1 < pattern.count && pattern[i+1] == #char "?" {
                if i + 2 < pattern.count && pattern[i+2] == #char "<" {
                    if i + 3 < pattern.count && pattern[i+3] != #char "=" && pattern[i+3] != #char "!" {
                        // Named capture: (?<name>...
                        j := i + 3;
                        name_start := j;
                        while j < pattern.count && pattern[j] != #char ">" {
                            j += 1;
                        }
                        if j >= pattern.count {
                            throw_exception(vm, "SyntaxError: Invalid regular expression: Unclosed named capture group name");
                            return false;
                        }
                        name := slice(pattern, name_start, j - name_start);
                        if name.count == 0 {
                            throw_exception(vm, "SyntaxError: Invalid regular expression: Empty capture group name");
                            return false;
                        }

                        // Check if name exists in current alternative of this scope or any ancestor scope
                        for s_idx: 0..scopes.count-1 {
                            for scopes[s_idx].current_alt_names {
                                if it == name {
                                    throw_exception(vm, tprint("SyntaxError: Duplicate capture group name '<%>' in the same alternative", name));
                                    return false;
                                }
                            }
                        }

                        // Add to current scope's current alt
                        curr := *scopes[scopes.count - 1];
                        array_add(*curr.current_alt_names, name);

                        // Push new scope for the contents of (?<name>...)
                        new_scope: Group_Scope;
                        new_scope.current_alt_names.allocator = temp;
                        new_scope.all_alt_names.allocator = temp;
                        array_add(*scopes, new_scope);

                        i = j + 1;
                        continue;
                    }
                }
            }

            // Normal or non-capturing group (
            new_scope: Group_Scope;
            new_scope.current_alt_names.allocator = temp;
            new_scope.all_alt_names.allocator = temp;
            array_add(*scopes, new_scope);
            i += 1;
            continue;
        }

        if pattern[i] == #char "|" {
            if scopes.count > 0 {
                curr := *scopes[scopes.count - 1];
                for name: curr.current_alt_names {
                    found := false;
                    for curr.all_alt_names if it == name { found = true; break; }
                    if !found array_add(*curr.all_alt_names, name);
                }
                curr.current_alt_names.count = 0;
            }
            i += 1;
            continue;
        }

        if pattern[i] == #char ")" {
            if scopes.count > 1 {
                top := scopes[scopes.count - 1];
                for name: top.current_alt_names {
                    found := false;
                    for top.all_alt_names if it == name { found = true; break; }
                    if !found array_add(*top.all_alt_names, name);
                }
                scopes.count -= 1;
                parent := *scopes[scopes.count - 1];
                for name: top.all_alt_names {
                    found := false;
                    for parent.current_alt_names if it == name { found = true; break; }
                    if !found array_add(*parent.current_alt_names, name);
                }
            }
            i += 1;
            continue;
        }

        i += 1;
    }

    return true;
}

preprocess_pattern_for_uniform :: (pattern: string) -> compiled_pattern: string, was_allocated: bool {
    has_transforms := false;
    for i: 0..pattern.count-2 {
        if pattern[i] == #char "\\" && pattern[i+1] == #char "c" {
            has_transforms = true;
            break;
        }
        if pattern[i] == #char "(" && pattern[i+1] == #char "?" {
            if i + 2 < pattern.count && pattern[i+2] == #char "<" {
                if i + 3 < pattern.count && pattern[i+3] != #char "=" && pattern[i+3] != #char "!" {
                    has_transforms = true;
                    break;
                }
            }
        }
    }
    if !has_transforms return pattern, false;

    builder: String_Builder;
    i := 0;
    while i < pattern.count {
        if pattern[i] == #char "\\" {
            if i + 1 < pattern.count && pattern[i+1] == #char "c" {
                if i + 2 < pattern.count {
                    ctrl := pattern[i+2];
                    if (ctrl >= #char "a" && ctrl <= #char "z") || (ctrl >= #char "A" && ctrl <= #char "Z") {
                        code := ctrl % 32;
                        print_to_builder(*builder, "\\x{%}", formatInt(code, base=16));
                        i += 3;
                        continue;
                    }
                }
            }
            append(*builder, pattern[i]);
            if i + 1 < pattern.count {
                append(*builder, pattern[i+1]);
                i += 2;
            } else {
                i += 1;
            }
            continue;
        }

        if pattern[i] == #char "(" && i + 1 < pattern.count && pattern[i+1] == #char "?" {
            if i + 2 < pattern.count && pattern[i+2] == #char "<" {
                if i + 3 < pattern.count && pattern[i+3] != #char "=" && pattern[i+3] != #char "!" {
                    j := i + 3;
                    while j < pattern.count && pattern[j] != #char ">" {
                        j += 1;
                    }
                    if j < pattern.count && pattern[j] == #char ">" {
                        append(*builder, #char "(");
                        i = j + 1;
                        continue;
                    }
                }
            }
        }

        append(*builder, pattern[i]);
        i += 1;
    }
    return builder_to_string(*builder), true;
}

regexp_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    pattern_is_regexp := ifx arguments.count > 0 then is_regexp(vm, arguments[0]) else false;
    if vm.has_exception return .{};

    flags_is_undefined := arguments.count <= 1 || arguments[1].type == .UNDEFINED;

    if !is_new {
        if pattern_is_regexp && flags_is_undefined {
            found_ctor, pattern_ctor := lookup_property(vm, arguments[0].object, "constructor");
            if vm.has_exception return .{};

            found_regexp, regexp_idx := get_global_index(vm, "RegExp");
            target_realm := ifx vm.current_realm then vm.current_realm else null;
            regexp_ctor := ifx found_regexp && target_realm then target_realm.globals[regexp_idx] else Value.{};

            if found_ctor && (values_strict_equal(pattern_ctor, regexp_ctor) || values_strict_equal(pattern_ctor, vm.current_native_callee)) {
                return arguments[0];
            }
        }
    }

    pattern := "";
    flags   := "";

    if arguments.count > 0 && arguments[0].type == .OBJECT && arguments[0].object && arguments[0].object.kind == .REGEXP {
        found_source, source_value := lookup_property(vm, arguments[0].object, "source");
        if vm.has_exception return .{};
        if found_source && source_value.type == .STRING {
            pattern = source_value.s;
        }

        if flags_is_undefined {
            found_flags, flags_value := lookup_property(vm, arguments[0].object, "flags");
            if vm.has_exception return .{};
            if found_flags && flags_value.type == .STRING {
                flags = flags_value.s;
            }
        } else if arguments[1].type != .UNDEFINED {
            flags = abstract_to_string(vm, arguments[1]);
            if vm.has_exception return .{};
        }
    } else if pattern_is_regexp {
        found_source, source_value := lookup_property(vm, arguments[0].object, "source");
        if vm.has_exception return .{};
        if found_source && source_value.type != .UNDEFINED {
            pattern = abstract_to_string(vm, source_value);
            if vm.has_exception return .{};
        }

        if flags_is_undefined {
            found_flags, flags_value := lookup_property(vm, arguments[0].object, "flags");
            if vm.has_exception return .{};
            if found_flags && flags_value.type != .UNDEFINED {
                flags = abstract_to_string(vm, flags_value);
                if vm.has_exception return .{};
            }
        } else {
            flags = abstract_to_string(vm, arguments[1]);
            if vm.has_exception return .{};
        }
    } else {
        if arguments.count > 0 && arguments[0].type != .UNDEFINED {
            pattern = abstract_to_string(vm, arguments[0]);
            if vm.has_exception return .{};
        }
        if !flags_is_undefined {
            flags = abstract_to_string(vm, arguments[1]);
            if vm.has_exception return .{};
        }
    }

    if !validate_regexp_pattern_and_flags(vm, pattern, flags) {
        return .{};
    }

    ok, proto := get_prototype_from_constructor(vm, this, vm.regexp_prototype, "RegExp");
    if !ok return .{};

    regexp_object := allocate_object(vm);
    regexp_object.prototype = proto;

    compiled_pattern, was_allocated := preprocess_pattern_for_uniform(pattern);
    defer if was_allocated free(compiled_pattern);

    parse_flags := Uniform.ParseFlags.LikePerl;
    if contains(flags, "i") {
        parse_flags |= .FoldCase;
    }
    if contains(flags, "m") {
        parse_flags &= ~.OneLine;
    }
    if contains(flags, "s") {
        parse_flags |= .DotNL;
    }

    regexp, success := Uniform.compile(compiled_pattern, parse_flags);
    if !success {
        error_message := tprint("SyntaxError: Invalid regular expression: %", pattern);
        throw_exception(vm, allocate_string(vm, error_message));
        return .{ type = .OBJECT, object = regexp_object };
    }

    regexp_object.kind   = .REGEXP;
    regexp_object.regexp = regexp;

    set_own_property(vm, regexp_object, "source",    .{ type = .STRING, s = allocate_string(vm, pattern) });
    set_own_property(vm, regexp_object, "flags",     .{ type = .STRING, s = allocate_string(vm, flags) });
    set_own_property(vm, regexp_object, "lastIndex", .{ type = .NUMBER, number = 0.0 });

    return .{ type = .OBJECT, object = regexp_object };
}

regexp_test :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .REGEXP {
        throw_exception(vm, "Method RegExp.prototype.test called on incompatible receiver");
        return .{ type = .BOOLEAN, boolean = false };
    }
    
    input_string := "undefined";
    if arguments.count > 0 {
        input_string = value_to_string(vm, arguments[0]);
    }
    
    flags_value := get_property_or_undefined(vm, this.object, "flags");
    flags := ifx flags_value.type == .STRING then flags_value.s else "";
    is_global := contains(flags, "g");
    is_sticky := contains(flags, "y");

    last_index := 0;
    if is_global || is_sticky {
        last_index_value := get_property_or_undefined(vm, this.object, "lastIndex");
        if last_index_value.type == .NUMBER {
            last_index = cast(int) last_index_value.number;
            if last_index < 0 last_index = 0;
        }
    }

    if last_index > input_string.count {
        if is_global || is_sticky {
            set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = 0.0 });
        }
        return .{ type = .BOOLEAN, boolean = false };
    }

    anchor: Uniform.Anchor = .UNANCHORED;
    if is_sticky anchor = .ANCHOR_START;

    matched, captures := Uniform.match(input_string, this.object.regexp, anchor, last_index);
    defer array_free(captures);
    
    if !matched {
        if is_global || is_sticky {
            set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = 0.0 });
        }
        return .{ type = .BOOLEAN, boolean = false };
    }

    match_index := last_index;
    if captures.count > 0 && captures[0].data >= input_string.data && captures[0].data <= input_string.data + input_string.count {
        match_index = cast(int)(captures[0].data - input_string.data);
    }
    
    if is_global || is_sticky {
        new_last_index := match_index + captures[0].count;
        set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = cast(float64) new_last_index });
    }
    
    return .{ type = .BOOLEAN, boolean = true };
}

regexp_exec :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .REGEXP {
        throw_exception(vm, "Method RegExp.prototype.exec called on incompatible receiver");
        return .{ type = .UNDEFINED };
    }
    
    input_string := "undefined";
    if arguments.count > 0 {
        input_string = value_to_string(vm, arguments[0]);
    }

    flags_value := get_property_or_undefined(vm, this.object, "flags");
    flags := ifx flags_value.type == .STRING then flags_value.s else "";
    is_global := contains(flags, "g");
    is_sticky := contains(flags, "y");

    last_index := 0;
    if is_global || is_sticky {
        last_index_value := get_property_or_undefined(vm, this.object, "lastIndex");
        if last_index_value.type == .NUMBER {
            last_index = cast(int) last_index_value.number;
            if last_index < 0 last_index = 0;
        }
    }

    if last_index > input_string.count {
        if is_global || is_sticky {
            set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = 0.0 });
        }
        return .{ type = .NULL };
    }

    anchor: Uniform.Anchor = .UNANCHORED;
    if is_sticky anchor = .ANCHOR_START;

    matched, captures := Uniform.match(input_string, this.object.regexp, anchor, last_index);
    defer array_free(captures);
    
    if !matched {
        if is_global || is_sticky {
            set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = 0.0 });
        }
        return .{ type = .NULL };
    }

    match_index := last_index;
    if captures.count > 0 && captures[0].data >= input_string.data && captures[0].data <= input_string.data + input_string.count {
        match_index = cast(int)(captures[0].data - input_string.data);
    }
    
    if is_global || is_sticky {
        new_last_index := match_index + captures[0].count;
        set_object_property(vm, this.object, "lastIndex", .{ type = .NUMBER, number = cast(float64) new_last_index });
    }
    
    array_object := allocate_object(vm);
    array_object.kind      = .ARRAY;
    array_object.prototype = vm.array_prototype;
    
    for captures {
        array_add(*array_object.elements, .{ type = .STRING, s = allocate_string(vm, it) });
    }
    
    set_object_property(vm, array_object, "length", .{ type = .NUMBER, number = cast(float64) captures.count });
    set_object_property(vm, array_object, "index",  .{ type = .NUMBER, number = cast(float64) match_index });
    set_object_property(vm, array_object, "input",  .{ type = .STRING, s = allocate_string(vm, input_string) });
    
    return .{ type = .OBJECT, object = array_object };
}

regexp_flag_getter :: (vm: *Vm, this: Value, flag_char: u8, getter_name: string) -> Value {
    if this.type != .OBJECT || !this.object {
        throw_exception(vm, tprint("TypeError: get % called on non-object", getter_name));
        return .{};
    }
    if this.object == vm.regexp_prototype {
        return .{ type = .UNDEFINED };
    }
    if this.object.kind != .REGEXP {
        throw_exception(vm, tprint("TypeError: get % called on incompatible receiver", getter_name));
        return .{};
    }
    flags_val := get_property_or_undefined(vm, this.object, "flags");
    flags := ifx flags_val.type == .STRING then flags_val.s else "";
    for 0..flags.count-1 {
        if flags[it] == flag_char return .{ type = .BOOLEAN, boolean = true };
    }
    return .{ type = .BOOLEAN, boolean = false };
}

regexp_global_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "g", "RegExp.prototype.global");
}

regexp_ignore_case_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "i", "RegExp.prototype.ignoreCase");
}

regexp_multiline_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "m", "RegExp.prototype.multiline");
}

regexp_dot_all_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "s", "RegExp.prototype.dotAll");
}

regexp_unicode_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "u", "RegExp.prototype.unicode");
}

regexp_unicode_sets_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "v", "RegExp.prototype.unicodeSets");
}

regexp_sticky_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "y", "RegExp.prototype.sticky");
}

regexp_has_indices_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return regexp_flag_getter(vm, this, #char "d", "RegExp.prototype.hasIndices");
}

regexp_source_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object {
        throw_exception(vm, "TypeError: get RegExp.prototype.source called on non-object");
        return .{};
    }
    if this.object == vm.regexp_prototype {
        return .{ type = .STRING, s = allocate_string(vm, "(?:)") };
    }
    if this.object.kind != .REGEXP {
        throw_exception(vm, "TypeError: get RegExp.prototype.source called on incompatible receiver");
        return .{};
    }
    if this.object.shape {
        offset, found := shape_lookup_property(this.object.shape, "source", -1);
        if found && offset < this.object.fields.count && this.object.fields[offset].type == .STRING {
            return this.object.fields[offset];
        }
    }
    return .{ type = .STRING, s = allocate_string(vm, "(?:)") };
}

regexp_flags_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object {
        throw_exception(vm, "TypeError: get RegExp.prototype.flags called on non-object");
        return .{};
    }
    if this.object == vm.regexp_prototype {
        return .{ type = .STRING, s = allocate_string(vm, "") };
    }
    if this.object.kind != .REGEXP {
        throw_exception(vm, "TypeError: get RegExp.prototype.flags called on incompatible receiver");
        return .{};
    }
    if this.object.shape {
        offset, found := shape_lookup_property(this.object.shape, "flags", -1);
        if found && offset < this.object.fields.count && this.object.fields[offset].type == .STRING {
            return this.object.fields[offset];
        }
    }
    return .{ type = .STRING, s = allocate_string(vm, "") };
}
