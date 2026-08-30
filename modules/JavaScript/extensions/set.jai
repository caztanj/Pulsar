#scope_module

init_vm_set :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Set", set_constructor, *vm.set_prototype, length = 0.0);
    if !object return;

    if !vm.iterator_prototype {
        vm.iterator_prototype = allocate_object(vm);
        vm.iterator_prototype.prototype = vm.object_prototype;
    }

    if !vm.set_iterator_prototype {
        vm.set_iterator_prototype = allocate_object(vm);
        vm.set_iterator_prototype.prototype = vm.iterator_prototype;
        add_instance_method(vm, vm.set_iterator_prototype, "next", set_iterator_next, length = 0.0);
        add_static_property(vm, vm.set_iterator_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Set Iterator" }, writable = false, enumerable = false, configurable = true);
    }

    add_static_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Set" }, writable = false, enumerable = false, configurable = true);

    add_instance_method(vm, prototype, "add",        set_add);
    add_instance_method(vm, prototype, "has",        set_has);
    add_instance_method(vm, prototype, "delete",     set_delete);
    add_instance_method(vm, prototype, "clear",      set_clear);
    add_instance_method(vm, prototype, "size",       set_size);
    add_instance_method(vm, prototype, "forEach",    set_for_each);
    add_instance_method(vm, prototype, "isSubsetOf", set_is_subset_of);
    add_instance_method(vm, prototype, "values",     set_values_method, length = 0.0);
    add_instance_method(vm, prototype, "keys",       set_values_method, length = 0.0);
    add_instance_method(vm, prototype, "entries",    set_entries_method, length = 0.0);
    add_instance_method(vm, prototype, "@@Symbol.iterator", set_values_method, length = 0.0);
}

#scope_file

set_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor Set requires 'new'");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.set_prototype, "Set");
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .SET;
    object.prototype = prototype;

    set_value := Value.{ type = .OBJECT, object = object };

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        populate_set_from_iterable(vm, set_value, arguments[0]);
        if vm.has_exception return .{};
    }

    return set_value;
}

populate_set_from_iterable :: (vm: *Vm, set_value: Value, iterable_value: Value) {
    if iterable_value.type == .UNDEFINED || iterable_value.type == .NULL return;

    found_adder, adder_value := lookup_property(vm, set_value.object, "add");
    if vm.has_exception return;
    if !found_adder || (adder_value.type != .FUNCTION && adder_value.type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: Set.prototype.add is not callable");
        return;
    }

    if iterable_value.type != .OBJECT && iterable_value.type != .ARRAY && iterable_value.type != .STRING {
        throw_exception(vm, "TypeError: Value is not iterable");
        return;
    }

    if iterable_value.type == .STRING {
        for 0..iterable_value.s.count - 1 {
            character_string := allocate_string(vm, slice(iterable_value.s, it, 1));
            call_value(vm, set_value, adder_value, .[.{ type = .STRING, s = character_string }]);
            if vm.has_exception return;
        }
        return;
    }

    iterator_object := iterable_value.object;
    if !iterator_object return;

    if iterable_value.type == .ARRAY || iterator_object.kind == .ARRAY {
        for entry_value: iterator_object.elements {
            if entry_value.type == .EMPTY continue;
            call_value(vm, set_value, adder_value, .[entry_value]);
            if vm.has_exception return;
        }
        return;
    }

    if iterator_object.kind == .SET {
        for entry_value: iterator_object.map_entries {
            call_value(vm, set_value, adder_value, .[entry_value]);
            if vm.has_exception return;
        }
        return;
    }

    found_iterator, iterator_function := lookup_property(vm, iterator_object, "@@Symbol.iterator");
    if found_iterator && (iterator_function.type == .FUNCTION || iterator_function.type == .NATIVE_FUNCTION) {
        iterator := call_value(vm, iterable_value, iterator_function, .[]);
        if vm.has_exception return;
        if iterator.type != .OBJECT && iterator.type != .ARRAY return;

        found_next, next_function := lookup_property(vm, iterator.object, "next");
        if !found_next || (next_function.type != .FUNCTION && next_function.type != .NATIVE_FUNCTION) {
            throw_exception(vm, "TypeError: Iterator next is not callable");
            return;
        }

        while true {
            next_result := call_value(vm, iterator, next_function, .[]);
            if vm.has_exception return;
            if next_result.type != .OBJECT && next_result.type != .ARRAY {
                throw_exception(vm, "TypeError: Iterator result is not an object");
                return;
            }

            found_done, done_value := lookup_property(vm, next_result.object, "done");
            if found_done && is_truthy(done_value) break;

            found_value, item_value := lookup_property(vm, next_result.object, "value");
            if found_value {
                call_value(vm, set_value, adder_value, .[item_value]);
                if vm.has_exception {
                    iterator_close(vm, iterator);
                    return;
                }
            }
        }
        return;
    }

    throw_exception(vm, "TypeError: Object is not iterable");
}

set_add :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .SET {
        if arguments.count < 1 return this;

        value  := arguments[0];
        object := this.object;

        for object.map_entries {
            if same_value_zero(it, value) {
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
            if same_value_zero(it, value) {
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
            if same_value_zero(it, value) {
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

        entry_index := 0;
        while entry_index < object.map_entries.count {
            call_arguments: [3] Value = .[
                object.map_entries[entry_index],
                object.map_entries[entry_index],
                this,
            ];

            call_value(vm, this_argument, callback, call_arguments);

            if vm.has_exception return .{};

            entry_index += 1;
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
    entry_index := 0;
    while entry_index < initial_size && entry_index < this.object.map_entries.count {
        element := this.object.map_entries[entry_index];

        call_arguments: [1] Value = .[ element ];
        result := call_value(vm, other, other_has, call_arguments);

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

        entry_index += 1;
    }

    return .{ type = .BOOLEAN, boolean = true };
}

create_set_iterator :: (vm: *Vm, set_value: Value, iteration_kind: int) -> Value {
    if set_value.type != .OBJECT || !set_value.object || set_value.object.kind != .SET {
        throw_exception(vm, "TypeError: Method called on incompatible receiver");
        return .{};
    }

    iterator_object := allocate_object(vm);
    iterator_object.kind = .SET_ITERATOR;
    iterator_object.prototype = vm.set_iterator_prototype;
    iterator_object.iterated_object = set_value.object;
    iterator_object.iterator_index = 0;
    iterator_object.iterator_kind = iteration_kind;

    return Value.{ type = .OBJECT, object = iterator_object };
}

set_values_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_set_iterator(vm, this, 2); // 2 = values
}

set_entries_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_set_iterator(vm, this, 0); // 0 = entries ([value, value])
}

set_iterator_next :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .SET_ITERATOR {
        throw_exception(vm, "TypeError: Method Set Iterator.prototype.next called on incompatible receiver");
        return .{};
    }

    iterator_object := this.object;
    set_object := iterator_object.iterated_object;

    if !set_object {
        return create_iterator_result_object(vm, Value.{ type = .UNDEFINED }, true);
    }

    number_of_entries := set_object.map_entries.count;
    index := iterator_object.iterator_index;

    while index < number_of_entries {
        entry_value := set_object.map_entries[index];
        iterator_object.iterator_index = index + 1;

        result_value: Value;
        if iterator_object.iterator_kind == 0 { // entries: [entry_value, entry_value]
            entry_array := allocate_object(vm);
            entry_array.kind = .ARRAY;
            entry_array.prototype = vm.array_prototype;
            array_add(*entry_array.elements, entry_value);
            array_add(*entry_array.elements, entry_value);
            result_value = Value.{ type = .OBJECT, object = entry_array };
        } else { // values / keys
            result_value = entry_value;
        }

        return create_iterator_result_object(vm, result_value, false);
    }

    iterator_object.iterated_object = null;
    return create_iterator_result_object(vm, Value.{ type = .UNDEFINED }, true);
}
