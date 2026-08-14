init_vm_regexp :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "RegExp", regexp_constructor, *vm.regexp_prototype, length = 2.0);
    if !object return;

    add_instance_method(vm, prototype, "test", regexp_test);
    add_instance_method(vm, prototype, "exec", regexp_exec);
}

regexp_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new && arguments.count > 0 && arguments[0].type == .OBJECT && arguments[0].object && arguments[0].object.kind == .REGEXP {
        if arguments.count == 1 || arguments[1].type == .UNDEFINED {
            return arguments[0];
        }
    }

    pattern := "";
    
    if arguments.count > 0 {
        if arguments[0].type == .OBJECT && arguments[0].object && arguments[0].object.kind == .REGEXP {
            found_source, source_value := lookup_property(vm, arguments[0].object, "source");
            if found_source && source_value.type == .STRING {
                pattern = allocate_string(vm, source_value.s);
            }
        } else if arguments[0].type != .UNDEFINED {
            pattern = value_to_string(vm, arguments[0]);
        }
    }
    
    flags := "";
    if arguments.count > 1 && arguments[1].type != .UNDEFINED {
        flags = value_to_string(vm, arguments[1]);
    }
    
    regexp_object := allocate_object(vm);
    regexp_object.prototype = vm.regexp_prototype;
    
    regexp, success := Uniform.compile(pattern);
    if !success {
        error_message := sprint("Invalid regular expression: %", pattern);
        throw_exception(vm, allocate_string(vm, error_message));
        free(error_message);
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
