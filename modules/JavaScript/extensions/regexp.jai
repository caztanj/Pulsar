init_vm_regexp :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "RegExp", regexp_constructor, *vm.regexp_prototype, length = 2.0);
    if !object return;

    add_instance_method(vm, prototype, "test", regexp_test);
    add_instance_method(vm, prototype, "exec", regexp_exec);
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

    if is_unicode {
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

    return true;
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
        } else {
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

    regexp, success := Uniform.compile(pattern);
    if !success {
        error_message := tprint("SyntaxError: Invalid regular expression: %", pattern);
        throw_exception(vm, allocate_string(vm, error_message));
        return .{ type = .OBJECT, object = regexp_object };
    }

    regexp_object.kind   = .REGEXP;
    regexp_object.regexp = regexp;

    set_object_property(vm, regexp_object, "source", .{ type = .STRING, s = allocate_string(vm, pattern) });
    set_object_property(vm, regexp_object, "flags",  .{ type = .STRING, s = allocate_string(vm, flags) });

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
