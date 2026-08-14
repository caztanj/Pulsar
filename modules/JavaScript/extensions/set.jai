init_vm_set :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Set", set_constructor, length = 0.0);
    if !object return;

    add_instance_method(vm, prototype, "add",        set_add);
    add_instance_method(vm, prototype, "has",        set_has);
    add_instance_method(vm, prototype, "delete",     set_delete);
    add_instance_method(vm, prototype, "clear",      set_clear);
    add_instance_method(vm, prototype, "size",       set_size);
    add_instance_method(vm, prototype, "forEach",    set_for_each);
    add_instance_method(vm, prototype, "isSubsetOf", set_is_subset_of);
}

set_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new return .{ type = .UNDEFINED };

    object := this.object;
    object.kind = .SET;

    return this;
}

set_add :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET {
        if arguments.count < 1 return this;

        value  := arguments[0];
        object := this.object;

        for object.map_entries {
            if values_strict_equal(it, value) {
                return this;
            }
        }

        array_add(*object.map_entries, value);
    }

    return this;
}

set_has :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET {
        if arguments.count < 1 return .{ type = .BOOLEAN, boolean = false };

        value  := arguments[0];
        object := this.object;

        for object.map_entries {
            if values_strict_equal(it, value) {
                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

set_delete :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET {
        if arguments.count < 1 return .{ type = .BOOLEAN, boolean = false };

        value  := arguments[0];
        object := this.object;

        for object.map_entries {
            if values_strict_equal(it, value) {
                array_ordered_remove_by_index(*object.map_entries, it_index);
                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

set_clear :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET array_reset(*this.object.map_entries);
    return .{ type = .UNDEFINED };
}

set_size :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET return .{ type = .NUMBER, number = cast(float64) this.object.map_entries.count };
    return .{ type = .NUMBER, number = 0.0 };
}

set_for_each :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];

        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;

        i := 0;
        while i < object.map_entries.count {
            arguments: [3] Value = .[
                object.map_entries[i],
                object.map_entries[i],
                this,
            ];

            call_value(vm, this_argument, callback, arguments);

            if vm.has_exception return .{};

            i += 1;
        }
    }

    return .{ type = .UNDEFINED };
}

set_is_subset_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .SET return .{ type = .BOOLEAN, boolean = false };

    if arguments.count < 1 return .{ type = .BOOLEAN, boolean = false };
    other := arguments[0];

    if other.type != .OBJECT return .{ type = .BOOLEAN, boolean = false };

    other_size_getter := get_property_or_undefined(vm, other.object, "size__getter__");
    other_size_value: Value;
    if other_size_getter.type == .FUNCTION || other_size_getter.type == .NATIVE_FUNCTION {
        other_size_value = call_value(vm, other, other_size_getter, .[]);
        if vm.has_exception return .{};
    } else {
        other_size_value = get_property_or_undefined(vm, other.object, "size");
    }

    other_size: float64 = 0;
    if other_size_value.type == .NUMBER then other_size = other_size_value.number;

    if this.object.map_entries.count > cast(int) other_size {
        return .{ type = .BOOLEAN, boolean = false };
    }

    other_keys_getter := get_property_or_undefined(vm, other.object, "keys__getter__");
    other_keys: Value;
    if other_keys_getter.type == .FUNCTION || other_keys_getter.type == .NATIVE_FUNCTION {
        other_keys = call_value(vm, other, other_keys_getter, .[]);
        if vm.has_exception return .{};
    } else {
        other_keys = get_property_or_undefined(vm, other.object, "keys");
    }

    other_has_getter := get_property_or_undefined(vm, other.object, "has__getter__");
    other_has: Value;
    if other_has_getter.type == .FUNCTION || other_has_getter.type == .NATIVE_FUNCTION {
        other_has = call_value(vm, other, other_has_getter, .[]);
        if vm.has_exception return .{};
    } else {
        other_has = get_property_or_undefined(vm, other.object, "has");
    }

    initial_size := this.object.map_entries.count;
    i := 0;
    while i < initial_size && i < this.object.map_entries.count {
        element := this.object.map_entries[i];

        call_args: [1] Value = .[ element ];
        result := call_value(vm, other, other_has, call_args);

        if vm.has_exception return .{};

        is_true := false;
        if result.type == .BOOLEAN {
            is_true = result.boolean;
        } else if result.type == .NUMBER {
            is_true = result.number != 0;
        } else if result.type == .OBJECT {
            is_true = true;
        } else if result.type == .STRING {
            is_true = result.s.count > 0;
        }

        if !is_true {
            return .{ type = .BOOLEAN, boolean = false };
        }

        i += 1;
    }

    return .{ type = .BOOLEAN, boolean = true };
}
