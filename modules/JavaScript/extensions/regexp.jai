#scope_module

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

#scope_file

is_braced_quantifier :: (pattern: string, index: int) -> is_quantifier: bool, length: int, min_value: int, max_value: int, has_error: bool {
    if index >= pattern.count || pattern[index] != #char "{" return false, 0, 0, 0, false;
    inner_index := index + 1;
    if inner_index >= pattern.count || !(pattern[inner_index] >= #char "0" && pattern[inner_index] <= #char "9") return false, 0, 0, 0, false;

    min_value := 0;
    while inner_index < pattern.count && pattern[inner_index] >= #char "0" && pattern[inner_index] <= #char "9" {
        min_value = min_value * 10 + (pattern[inner_index] - #char "0");
        inner_index += 1;
    }

    if inner_index < pattern.count && pattern[inner_index] == #char "}" {
        length := (inner_index + 1) - index;
        return true, length, min_value, min_value, false;
    }

    if inner_index < pattern.count && pattern[inner_index] == #char "," {
        inner_index += 1;
        if inner_index < pattern.count && pattern[inner_index] == #char "}" {
            length := (inner_index + 1) - index;
            return true, length, min_value, -1, false;
        }
        if inner_index < pattern.count && pattern[inner_index] >= #char "0" && pattern[inner_index] <= #char "9" {
            max_value := 0;
            while inner_index < pattern.count && pattern[inner_index] >= #char "0" && pattern[inner_index] <= #char "9" {
                max_value = max_value * 10 + (pattern[inner_index] - #char "0");
                inner_index += 1;
            }
            if inner_index < pattern.count && pattern[inner_index] == #char "}" {
                length := (inner_index + 1) - index;
                has_error := (min_value > max_value);
                return true, length, min_value, max_value, has_error;
            }
        }
    }

    return false, 0, 0, 0, false;
}

validate_regexp_pattern_and_flags :: (vm: *Vm, pattern: string, flags: string) -> bool {
    valid_flags := "gimsuyvd";
    for flag_index: 0..flags.count-1 {
        character := flags[flag_index];
        found := false;
        for search_index: 0..valid_flags.count-1 {
            if valid_flags[search_index] == character { found = true; break; }
        }
        if !found {
            throw_exception(vm, tprint("SyntaxError: Invalid regular expression flags: %", flags));
            return false;
        }
        for duplicate_index: flag_index+1..flags.count-1 {
            if flags[duplicate_index] == character {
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
        pattern_index := 0;
        while pattern_index < pattern.count {
            if pattern[pattern_index] == #char "\\" {
                pattern_index += 2;
                continue;
            }
            if pattern[pattern_index] == #char "[" && !in_class {
                in_class = true;
                pattern_index += 1;
                continue;
            }
            if pattern[pattern_index] == #char "]" && in_class {
                in_class = false;
                pattern_index += 1;
                continue;
            }
            if in_class {
                pattern_index += 1;
                continue;
            }

            if pattern[pattern_index] == #char "(" && pattern_index + 1 < pattern.count && pattern[pattern_index + 1] == #char "?" {
                inner_index := pattern_index + 2;
                if inner_index < pattern.count {
                    character := pattern[inner_index];
                    if character == #char "=" || character == #char "!" || character == #char ":" || character == #char "<" {
                        pattern_index += 2;
                        continue;
                    }
                    add_flags_start := inner_index;
                    while inner_index < pattern.count && pattern[inner_index] != #char "-" && pattern[inner_index] != #char ":" && pattern[inner_index] != #char ")" {
                        inner_index += 1;
                    }
                    add_flags := slice(pattern, add_flags_start, inner_index - add_flags_start);

                    has_remove := false;
                    remove_flags := "";
                    if inner_index < pattern.count && pattern[inner_index] == #char "-" {
                        has_remove = true;
                        inner_index += 1;
                        remove_flags_start := inner_index;
                        while inner_index < pattern.count && pattern[inner_index] != #char ":" && pattern[inner_index] != #char ")" {
                            inner_index += 1;
                        }
                        remove_flags = slice(pattern, remove_flags_start, inner_index - remove_flags_start);
                    }

                    if inner_index >= pattern.count || pattern[inner_index] != #char ":" {
                        throw_exception(vm, "SyntaxError: Invalid modifier group syntax in regular expression");
                        return false;
                    }

                    if has_remove && add_flags.count == 0 && remove_flags.count == 0 {
                        throw_exception(vm, "SyntaxError: Invalid modifier group (?-:...) with both add and remove empty");
                        return false;
                    }

                    for attribute_index: 0..add_flags.count-1 {
                        flag_character := add_flags[attribute_index];
                        if flag_character != #char "i" && flag_character != #char "m" && flag_character != #char "s" {
                            throw_exception(vm, "SyntaxError: Invalid modifier flag in regular expression");
                            return false;
                        }
                        for attribute_index_2: attribute_index+1..add_flags.count-1 {
                            if add_flags[attribute_index_2] == flag_character {
                                throw_exception(vm, "SyntaxError: Duplicate modifier flag in regular expression");
                                return false;
                            }
                        }
                    }

                    if has_remove {
                        for realm_index: 0..remove_flags.count-1 {
                            flag_character := remove_flags[realm_index];
                            if flag_character != #char "i" && flag_character != #char "m" && flag_character != #char "s" {
                                throw_exception(vm, "SyntaxError: Invalid modifier flag in regular expression");
                                return false;
                            }
                            for realm_index_2: realm_index+1..remove_flags.count-1 {
                                if remove_flags[realm_index_2] == flag_character {
                                    throw_exception(vm, "SyntaxError: Duplicate modifier flag in regular expression");
                                    return false;
                                }
                            }
                            for attribute_index: 0..add_flags.count-1 {
                                if add_flags[attribute_index] == flag_character {
                                    throw_exception(vm, "SyntaxError: Modifier flag cannot be both added and removed in regular expression");
                                    return false;
                                }
                            }
                        }
                    }

                    pattern_index = inner_index + 1;
                    continue;
                }
            }

            pattern_index += 1;
        }
    }

    // Validate quantifiers
    {
        in_class := false;
        can_quantify := false;
        is_quantified := false;
        pattern_index := 0;
        while pattern_index < pattern.count {
            if pattern[pattern_index] == #char "\\" {
                pattern_index += 2;
                if !in_class {
                    can_quantify = true;
                    is_quantified = false;
                }
                continue;
            }

            if pattern[pattern_index] == #char "[" && !in_class {
                in_class = true;
                pattern_index += 1;
                continue;
            }

            if pattern[pattern_index] == #char "]" && in_class {
                in_class = false;
                can_quantify = true;
                is_quantified = false;
                pattern_index += 1;
                continue;
            }

            if in_class {
                pattern_index += 1;
                continue;
            }

            if pattern[pattern_index] == #char "(" {
                if pattern_index + 1 < pattern.count && pattern[pattern_index + 1] == #char "?" {
                    pattern_index += 2;
                } else {
                    pattern_index += 1;
                }
                can_quantify = false;
                is_quantified = false;
                continue;
            }

            if pattern[pattern_index] == #char ")" {
                can_quantify = true;
                is_quantified = false;
                pattern_index += 1;
                continue;
            }

            if pattern[pattern_index] == #char "|" {
                can_quantify = false;
                is_quantified = false;
                pattern_index += 1;
                continue;
            }

            if pattern[pattern_index] == #char "*" || pattern[pattern_index] == #char "+" {
                if !can_quantify {
                    throw_exception(vm, tprint("SyntaxError: Invalid regular expression quantifier '%' without target", pattern[pattern_index]));
                    return false;
                }
                pattern_index += 1;
                if pattern_index < pattern.count && pattern[pattern_index] == #char "?" pattern_index += 1;
                can_quantify = false;
                is_quantified = true;
                continue;
            }

            if pattern[pattern_index] == #char "?" {
                if !can_quantify {
                    throw_exception(vm, "SyntaxError: Invalid regular expression quantifier '?' without target");
                    return false;
                }
                pattern_index += 1;
                if pattern_index < pattern.count && pattern[pattern_index] == #char "?" pattern_index += 1;
                can_quantify = false;
                is_quantified = true;
                continue;
            }

            if pattern[pattern_index] == #char "{" {
                is_quantifier, quantifier_length, min_value, max_value, error_message := is_braced_quantifier(pattern, pattern_index);
                if is_quantifier {
                    if error_message {
                        throw_exception(vm, "SyntaxError: Invalid regular expression quantifier: numbers out of order in {}");
                        return false;
                    }
                    if !can_quantify {
                        throw_exception(vm, "SyntaxError: Invalid regular expression quantifier '{}' without target");
                        return false;
                    }
                    pattern_index += quantifier_length;
                    if pattern_index < pattern.count && pattern[pattern_index] == #char "?" pattern_index += 1;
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
                    pattern_index += 1;
                    continue;
                }
            }

            can_quantify = true;
            is_quantified = false;
            pattern_index += 1;
        }
    }

    if is_unicode {
        // Validate character class ranges
        {
            pattern_index := 0;
            while pattern_index < pattern.count {
                if pattern[pattern_index] == #char "\\" {
                    pattern_index += 2;
                    continue;
                }
                if pattern[pattern_index] == #char "[" {
                    pattern_index += 1;
                    if pattern_index < pattern.count && pattern[pattern_index] == #char "^" pattern_index += 1;

                    has_prev_atom := false;
                    prev_is_class_escape := false;

                    while pattern_index < pattern.count && pattern[pattern_index] != #char "]" {
                        if pattern[pattern_index] == #char "-" && has_prev_atom {
                            is_atom, next_is_class_escape, after_atom_index := parse_unicode_class_atom(pattern, pattern_index + 1);
                            if is_atom {
                                if prev_is_class_escape || next_is_class_escape {
                                    throw_exception(vm, "SyntaxError: Invalid regular expression: Character class escape not allowed in range in unicode regular expression");
                                    return false;
                                }
                                pattern_index = after_atom_index;
                                has_prev_atom = false;
                                prev_is_class_escape = false;
                                continue;
                            }
                        }

                        is_atom, is_class_escape, next_index := parse_unicode_class_atom(pattern, pattern_index);
                        if !is_atom break;
                        pattern_index = next_index;
                        has_prev_atom = true;
                        prev_is_class_escape = is_class_escape;
                    }

                    if pattern_index < pattern.count && pattern[pattern_index] == #char "]" {
                        pattern_index += 1;
                    }
                    continue;
                }
                pattern_index += 1;
            }
        }

        capture_groups := 0;
        in_class := false;
        pattern_index := 0;
        while pattern_index < pattern.count {
            if pattern[pattern_index] == #char "\\" {
                pattern_index += 2;
                continue;
            }
            if pattern[pattern_index] == #char "[" && !in_class {
                in_class = true;
                pattern_index += 1;
                continue;
            }
            if pattern[pattern_index] == #char "]" && in_class {
                in_class = false;
                pattern_index += 1;
                continue;
            }
            if !in_class && pattern[pattern_index] == #char "(" {
                if pattern_index + 1 < pattern.count && pattern[pattern_index + 1] == #char "?" {
                    if pattern_index + 2 < pattern.count && pattern[pattern_index + 2] == #char "<" {
                        if pattern_index + 3 < pattern.count && pattern[pattern_index + 3] != #char "=" && pattern[pattern_index + 3] != #char "!" {
                            capture_groups += 1;
                        }
                    }
                } else {
                    capture_groups += 1;
                }
            }
            pattern_index += 1;
        }

        in_class = false;
        pattern_index = 0;
        while pattern_index < pattern.count {
            if pattern[pattern_index] == #char "\\" {
                if pattern_index + 1 >= pattern.count {
                    throw_exception(vm, "SyntaxError: Incomplete escape sequence in regular expression");
                    return false;
                }
                next_character := pattern[pattern_index + 1];
                if next_character == #char "0" {
                    if pattern_index + 2 < pattern.count && pattern[pattern_index + 2] >= #char "0" && pattern[pattern_index + 2] <= #char "9" {
                        throw_exception(vm, tprint("SyntaxError: Invalid octal escape '\0%' in unicode regular expression", pattern[pattern_index + 2]));
                        return false;
                    }
                    pattern_index += 2;
                    continue;
                } else if next_character >= #char "1" && next_character <= #char "9" {
                    if in_class {
                        throw_exception(vm, "SyntaxError: Invalid decimal escape in character class in unicode regular expression");
                        return false;
                    }
                    number_value := 0;
                    inner_index := pattern_index + 1;
                    while inner_index < pattern.count && pattern[inner_index] >= #char "0" && pattern[inner_index] <= #char "9" {
                        number_value = number_value * 10 + (pattern[inner_index] - #char "0");
                        inner_index += 1;
                    }
                    if number_value > capture_groups {
                        throw_exception(vm, tprint("SyntaxError: Invalid backreference \% in unicode regular expression", number_value));
                        return false;
                    }
                    pattern_index = inner_index;
                    continue;
                } else if next_character == #char "c" {
                    if pattern_index + 2 >= pattern.count {
                        throw_exception(vm, "SyntaxError: \\c must be followed by a control letter in unicode regular expression");
                        return false;
                    }
                    control_character := pattern[pattern_index + 2];
                    if !((control_character >= #char "a" && control_character <= #char "z") || (control_character >= #char "A" && control_character <= #char "Z")) {
                        throw_exception(vm, tprint("SyntaxError: Invalid control letter '\\c%' in unicode regular expression", control_character));
                        return false;
                    }
                    pattern_index += 3;
                    continue;
                }
                pattern_index += 2;
                continue;
            }

            if pattern[pattern_index] == #char "[" && !in_class {
                in_class = true;
            } else if pattern[pattern_index] == #char "]" && in_class {
                in_class = false;
            }
            pattern_index += 1;
        }
    }

    if !validate_named_capture_groups(vm, pattern) {
        return false;
    }

    return true;
}

parse_unicode_class_atom :: (pattern: string, index: int) -> is_atom: bool, is_class_escape: bool, next_index: int {
    if index >= pattern.count || pattern[index] == #char "]" return false, false, index;

    if pattern[index] == #char "\\" {
        if index + 1 >= pattern.count return false, false, index;
        character := pattern[index + 1];
        if character == #char "d" || character == #char "D" || character == #char "s" || character == #char "S" || character == #char "w" || character == #char "W" {
            return true, true, index + 2;
        }
        if character == #char "p" || character == #char "P" {
            inner_index := index + 2;
            if inner_index < pattern.count && pattern[inner_index] == #char "{" {
                while inner_index < pattern.count && pattern[inner_index] != #char "}" inner_index += 1;
                if inner_index < pattern.count inner_index += 1;
            }
            return true, true, inner_index;
        }
        if character == #char "u" && index + 2 < pattern.count && pattern[index + 2] == #char "{" {
            inner_index := index + 3;
            while inner_index < pattern.count && pattern[inner_index] != #char "}" inner_index += 1;
            if inner_index < pattern.count inner_index += 1;
            return true, false, inner_index;
        }
        if character == #char "u" {
            return true, false, min(index + 6, pattern.count);
        }
        if character == #char "x" {
            return true, false, min(index + 4, pattern.count);
        }
        if character == #char "c" {
            return true, false, min(index + 3, pattern.count);
        }
        return true, false, index + 2;
    }

    return true, false, index + 1;
}

validate_named_capture_groups :: (vm: *Vm, pattern: string) -> bool {
    scopes: [..] Group_Scope;
    scopes.allocator = temp;
    
    initial_scope: Group_Scope;
    initial_scope.current_alt_names.allocator = temp;
    initial_scope.all_alt_names.allocator = temp;
    array_add(*scopes, initial_scope);

    in_class := false;
    pattern_index := 0;
    while pattern_index < pattern.count {
        if pattern[pattern_index] == #char "\\" {
            pattern_index += 2;
            continue;
        }

        if pattern[pattern_index] == #char "[" && !in_class {
            in_class = true;
            pattern_index += 1;
            continue;
        }
        if pattern[pattern_index] == #char "]" && in_class {
            in_class = false;
            pattern_index += 1;
            continue;
        }
        if in_class {
            pattern_index += 1;
            continue;
        }

        if pattern[pattern_index] == #char "(" {
            if pattern_index + 1 < pattern.count && pattern[pattern_index + 1] == #char "?" {
                if pattern_index + 2 < pattern.count && pattern[pattern_index + 2] == #char "<" {
                    if pattern_index + 3 < pattern.count && pattern[pattern_index + 3] != #char "=" && pattern[pattern_index + 3] != #char "!" {
                        // Named capture: (?<name>...
                        inner_index := pattern_index + 3;
                        name_start := inner_index;
                        while inner_index < pattern.count && pattern[inner_index] != #char ">" {
                            inner_index += 1;
                        }
                        if inner_index >= pattern.count {
                            throw_exception(vm, "SyntaxError: Invalid regular expression: Unclosed named capture group name");
                            return false;
                        }
                        name := slice(pattern, name_start, inner_index - name_start);
                        if name.count == 0 {
                            throw_exception(vm, "SyntaxError: Invalid regular expression: Empty capture group name");
                            return false;
                        }

                        // Check if name exists in current alternative of this scope or any ancestor scope
                        for source_index: 0..scopes.count-1 {
                            for scopes[source_index].current_alt_names {
                                if it == name {
                                    throw_exception(vm, tprint("SyntaxError: Duplicate capture group name '<%>' in the same alternative", name));
                                    return false;
                                }
                            }
                        }

                        // Add to current scope's current alt
                        current_scope := *scopes[scopes.count - 1];
                        array_add(*current_scope.current_alt_names, name);

                        // Push new scope for the contents of (?<name>...)
                        new_scope: Group_Scope;
                        new_scope.current_alt_names.allocator = temp;
                        new_scope.all_alt_names.allocator = temp;
                        array_add(*scopes, new_scope);

                        pattern_index = inner_index + 1;
                        continue;
                    }
                }
            }

            // Normal or non-capturing group (
            new_scope: Group_Scope;
            new_scope.current_alt_names.allocator = temp;
            new_scope.all_alt_names.allocator = temp;
            array_add(*scopes, new_scope);
            pattern_index += 1;
            continue;
        }

        if pattern[pattern_index] == #char "|" {
            if scopes.count > 0 {
                current_scope := *scopes[scopes.count - 1];
                for name: current_scope.current_alt_names {
                    found := false;
                    for current_scope.all_alt_names if it == name { found = true; break; }
                    if !found array_add(*current_scope.all_alt_names, name);
                }
                current_scope.current_alt_names.count = 0;
            }
            pattern_index += 1;
            continue;
        }

        if pattern[pattern_index] == #char ")" {
            if scopes.count > 1 {
                top_scope := scopes[scopes.count - 1];
                for name: top_scope.current_alt_names {
                    found := false;
                    for top_scope.all_alt_names if it == name { found = true; break; }
                    if !found array_add(*top_scope.all_alt_names, name);
                }
                scopes.count -= 1;
                parent := *scopes[scopes.count - 1];
                for name: top_scope.all_alt_names {
                    found := false;
                    for parent.current_alt_names if it == name { found = true; break; }
                    if !found array_add(*parent.current_alt_names, name);
                }
            }
            pattern_index += 1;
            continue;
        }

        pattern_index += 1;
    }

    return true;
}

preprocess_pattern_for_uniform :: (pattern: string) -> compiled_pattern: string, was_allocated: bool {
    has_transforms := false;
    for pattern_index: 0..pattern.count-2 {
        if pattern[pattern_index] == #char "\\" && pattern[pattern_index+1] == #char "c" {
            has_transforms = true;
            break;
        }
        if pattern[pattern_index] == #char "(" && pattern[pattern_index+1] == #char "?" {
            if pattern_index + 2 < pattern.count && pattern[pattern_index+2] == #char "<" {
                if pattern_index + 3 < pattern.count && pattern[pattern_index+3] != #char "=" && pattern[pattern_index+3] != #char "!" {
                    has_transforms = true;
                    break;
                }
            }
        }
    }
    if !has_transforms return pattern, false;

    builder: String_Builder;
    pattern_index := 0;
    while pattern_index < pattern.count {
        if pattern[pattern_index] == #char "\\" {
            if pattern_index + 1 < pattern.count && pattern[pattern_index+1] == #char "c" {
                if pattern_index + 2 < pattern.count {
                    control_character := pattern[pattern_index+2];
                    if (control_character >= #char "a" && control_character <= #char "z") || (control_character >= #char "A" && control_character <= #char "Z") {
                        code := control_character % 32;
                        print_to_builder(*builder, "\\x{%}", formatInt(code, base=16));
                        pattern_index += 3;
                        continue;
                    }
                }
            }
            append(*builder, pattern[pattern_index]);
            if pattern_index + 1 < pattern.count {
                append(*builder, pattern[pattern_index+1]);
                pattern_index += 2;
            } else {
                pattern_index += 1;
            }
            continue;
        }

        if pattern[pattern_index] == #char "(" && pattern_index + 1 < pattern.count && pattern[pattern_index+1] == #char "?" {
            if pattern_index + 2 < pattern.count && pattern[pattern_index+2] == #char "<" {
                if pattern_index + 3 < pattern.count && pattern[pattern_index+3] != #char "=" && pattern[pattern_index+3] != #char "!" {
                    inner_index := pattern_index + 3;
                    while inner_index < pattern.count && pattern[inner_index] != #char ">" {
                        inner_index += 1;
                    }
                    if inner_index < pattern.count && pattern[inner_index] == #char ">" {
                        append(*builder, #char "(");
                        pattern_index = inner_index + 1;
                        continue;
                    }
                }
            }
        }

        append(*builder, pattern[pattern_index]);
        pattern_index += 1;
    }
    return builder_to_string(*builder), true;
}

regexp_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    pattern_is_regexp := ifx arguments.count > 0 then is_regexp(vm, arguments[0]) else false;
    if vm.has_exception return .{};

    flags_is_undefined := arguments.count <= 1 || arguments[1].type == .UNDEFINED;

    if !is_new {
        if pattern_is_regexp && flags_is_undefined {
            found_constructor, pattern_constructor := lookup_property(vm, arguments[0].object, "constructor");
            if vm.has_exception return .{};

            found_regexp, regexp_index := get_global_index(vm, "RegExp");
            target_realm := ifx vm.current_realm then vm.current_realm else null;
            regexp_constructor_value := ifx found_regexp && target_realm then target_realm.globals[regexp_index] else Value.{};

            if found_constructor && (values_strict_equal(pattern_constructor, regexp_constructor_value) || values_strict_equal(pattern_constructor, vm.current_native_callee)) {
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

    ok, prototype := get_prototype_from_constructor(vm, this, vm.regexp_prototype, "RegExp");
    if !ok return .{};

    regexp_object := allocate_object(vm);
    regexp_object.prototype = prototype;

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

regexp_flag_getter :: (vm: *Vm, this: Value, flag_character: u8, getter_name: string) -> Value {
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
    flags_value := get_property_or_undefined(vm, this.object, "flags");
    flags := ifx flags_value.type == .STRING then flags_value.s else "";
    for 0..flags.count-1 {
        if flags[it] == flag_character return .{ type = .BOOLEAN, boolean = true };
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

Group_Scope :: struct {
    current_alt_names: [..] string;
    all_alt_names:     [..] string;
}
