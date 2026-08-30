#scope_module

init_vm_map :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Map", map_constructor, *vm.map_prototype, length = 0.0);
    if !object return;

    if !vm.iterator_prototype {
        vm.iterator_prototype = allocate_object(vm);
        vm.iterator_prototype.prototype = vm.object_prototype;
    }

    if !vm.map_iterator_prototype {
        vm.map_iterator_prototype = allocate_object(vm);
        vm.map_iterator_prototype.prototype = vm.iterator_prototype;
        add_instance_method(vm, vm.map_iterator_prototype, "next", map_iterator_next, length = 0.0);
        add_static_property(vm, vm.map_iterator_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Map Iterator" }, writable = false, enumerable = false, configurable = true);
    }

    add_static_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Map" }, writable = false, enumerable = false, configurable = true);

    add_instance_method(vm, prototype, "set",      map_set);
    add_instance_method(vm, prototype, "get",      map_get);
    add_instance_method(vm, prototype, "has",      map_has);
    add_instance_method(vm, prototype, "delete",   map_delete);
    add_instance_method(vm, prototype, "clear",    map_clear);
    add_instance_method(vm, prototype, "size",     map_size);
    add_instance_method(vm, prototype, "forEach",  map_for_each);
    add_instance_method(vm, prototype, "entries",  map_entries_method, length = 0.0);
    add_instance_method(vm, prototype, "keys",     map_keys_method, length = 0.0);
    add_instance_method(vm, prototype, "values",   map_values_method, length = 0.0);
    add_instance_method(vm, prototype, "@@Symbol.iterator", map_entries_method, length = 0.0);
}

create_iterator_result_object :: (vm: *Vm, value: Value, done: bool) -> Value {
    result_object := allocate_object(vm);
    result_object.prototype = vm.object_prototype;
    set_object_property(vm, result_object, "value", value);
    set_object_property(vm, result_object, "done", Value.{ type = .BOOLEAN, boolean = done });
    return Value.{ type = .OBJECT, object = result_object };
}

#scope_file

map_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor Map requires 'new'");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.map_prototype, "Map");
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .MAP;
    object.prototype = prototype;

    map_value := Value.{ type = .OBJECT, object = object };

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        populate_map_from_iterable(vm, map_value, arguments[0]);
        if vm.has_exception return .{};
    }

    return map_value;
}

populate_map_from_iterable :: (vm: *Vm, map_value: Value, iterable_value: Value) {
    if iterable_value.type == .UNDEFINED || iterable_value.type == .NULL return;

    found_adder, adder_value := lookup_property(vm, map_value.object, "set");
    if vm.has_exception return;
    if !found_adder || (adder_value.type != .FUNCTION && adder_value.type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: Map.prototype.set is not callable");
        return;
    }

    if iterable_value.type != .OBJECT && iterable_value.type != .ARRAY {
        throw_exception(vm, "TypeError: Iterator value is not an object");
        return;
    }

    iterable_object := iterable_value.object;
    if !iterable_object return;

    if iterable_value.type == .ARRAY || iterable_object.kind == .ARRAY {
        for entry_value: iterable_object.elements {
            if entry_value.type == .EMPTY continue;
            if entry_value.type != .OBJECT && entry_value.type != .ARRAY {
                throw_exception(vm, "TypeError: Iterator value is not an entry object");
                return;
            }
            entry_object := entry_value.object;
            key: Value = .{ type = .UNDEFINED };
            element_value: Value = .{ type = .UNDEFINED };
            if entry_object {
                found_key, key_value := lookup_property(vm, entry_object, "0");
                if vm.has_exception return;
                if found_key key = key_value;

                found_value, value_value := lookup_property(vm, entry_object, "1");
                if vm.has_exception return;
                if found_value element_value = value_value;
            }
            call_value(vm, map_value, adder_value, .[key, element_value]);
            if vm.has_exception return;
        }
        return;
    }

    if iterable_object.kind == .MAP {
        for 0..iterable_object.map_entries.count / 2 - 1 {
            key := iterable_object.map_entries[it * 2];
            value := iterable_object.map_entries[it * 2 + 1];
            call_value(vm, map_value, adder_value, .[key, value]);
            if vm.has_exception return;
        }
        return;
    }

    found_iterator, iterator_function := lookup_property(vm, iterable_object, "@@Symbol.iterator");
    if vm.has_exception return;
    if found_iterator && (iterator_function.type == .FUNCTION || iterator_function.type == .NATIVE_FUNCTION) {
        iterator := call_value(vm, iterable_value, iterator_function, .[]);
        if vm.has_exception return;
        if iterator.type != .OBJECT && iterator.type != .ARRAY return;

        found_next, next_function := lookup_property(vm, iterator.object, "next");
        if vm.has_exception return;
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
            if vm.has_exception return;
            if found_done && is_truthy(done_value) break;

            found_value, item_value := lookup_property(vm, next_result.object, "value");
            if vm.has_exception return;
            if !found_value || (item_value.type != .OBJECT && item_value.type != .ARRAY) || !item_value.object {
                throw_exception(vm, "TypeError: Iterator value is not an entry object");
                iterator_close(vm, iterator);
                return;
            }

            entry_object := item_value.object;
            key: Value = .{ type = .UNDEFINED };
            element_value: Value = .{ type = .UNDEFINED };

            found_key, key_value := lookup_property(vm, entry_object, "0");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return;
            }
            if found_key key = key_value;

            found_element_value, value_value := lookup_property(vm, entry_object, "1");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return;
            }
            if found_element_value element_value = value_value;

            call_value(vm, map_value, adder_value, .[key, element_value]);
            if vm.has_exception {
                iterator_close(vm, iterator);
                return;
            }
        }
        return;
    }

    throw_exception(vm, "TypeError: Object is not iterable");
}

map_set :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        if arguments.count < 1 return this;

        key   := arguments[0];
        value := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;

        for 0..object.map_entries.count / 2 - 1 {
            if same_value_zero(object.map_entries[it * 2], key) {
                object.map_entries[it * 2 + 1] = value;
                return this;
            }
        }

        array_add(*object.map_entries, key);
        array_add(*object.map_entries, value);
    }

    return this;
}

map_get :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        if arguments.count < 1 return .{ type = .UNDEFINED };

        key := arguments[0];

        object := this.object;

        for 0..object.map_entries.count / 2 - 1 {
            if same_value_zero(object.map_entries[it * 2], key) {
                return object.map_entries[it * 2 + 1];
            }
        }
    }

    return .{ type = .UNDEFINED };
}

map_has :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        if arguments.count < 1 return .{ type = .BOOLEAN, boolean = false };

        key := arguments[0];

        object := this.object;

        for 0..object.map_entries.count / 2 - 1 {
            if same_value_zero(object.map_entries[it * 2], key) {
                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

map_delete :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        if arguments.count < 1 return .{ type = .BOOLEAN, boolean = false };

        key := arguments[0];

        object := this.object;

        for 0..object.map_entries.count / 2 - 1 {
            if same_value_zero(object.map_entries[it * 2], key) {
                array_ordered_remove_by_index(*object.map_entries, it * 2 + 1);
                array_ordered_remove_by_index(*object.map_entries, it * 2);

                return .{ type = .BOOLEAN, boolean = true };
            }
        }
    }

    return .{ type = .BOOLEAN, boolean = false };
}

map_clear :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        array_reset(*this.object.map_entries);
    }

    return .{ type = .UNDEFINED };
}

map_size :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        return .{ type = .NUMBER, number = cast(float64) (this.object.map_entries.count / 2) };
    }

    return .{ type = .NUMBER, number = 0.0 };
}

map_for_each :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .MAP {
        if arguments.count == 0 return .{ type = .UNDEFINED };

        callback := arguments[0];

        if callback.type != .FUNCTION && callback.type != .NATIVE_FUNCTION return .{ type = .UNDEFINED };

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        object := this.object;

        entry_index := 0;
        while entry_index < object.map_entries.count / 2 {
            arguments: [3] Value = .[
                object.map_entries[entry_index * 2 + 1],
                object.map_entries[entry_index * 2],
                this,
            ];

            call_value(vm, this_argument, callback, arguments);

            if vm.has_exception return .{};

            entry_index += 1;
        }
    }

    return .{ type = .UNDEFINED };
}

create_map_iterator :: (vm: *Vm, map_value: Value, iteration_kind: int) -> Value {
    if map_value.type != .OBJECT || !map_value.object || map_value.object.kind != .MAP {
        throw_exception(vm, "TypeError: Method called on incompatible receiver");
        return .{};
    }

    iterator_object := allocate_object(vm);
    iterator_object.kind = .MAP_ITERATOR;
    iterator_object.prototype = vm.map_iterator_prototype;
    iterator_object.iterated_object = map_value.object;
    iterator_object.iterator_index = 0;
    iterator_object.iterator_kind = iteration_kind;

    return Value.{ type = .OBJECT, object = iterator_object };
}

map_entries_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_map_iterator(vm, this, 0); // 0 = entries (key+value)
}

map_keys_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_map_iterator(vm, this, 1); // 1 = keys
}

map_values_method :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return create_map_iterator(vm, this, 2); // 2 = values
}

map_iterator_next :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .MAP_ITERATOR {
        throw_exception(vm, "TypeError: Method Map Iterator.prototype.next called on incompatible receiver");
        return .{};
    }

    iterator_object := this.object;
    map_object      := iterator_object.iterated_object;

    if !map_object {
        return create_iterator_result_object(vm, Value.{ type = .UNDEFINED }, true);
    }

    entries_count := map_object.map_entries.count / 2;
    index         := iterator_object.iterator_index;

    while index < entries_count {
        key   := map_object.map_entries[index * 2];
        value := map_object.map_entries[index * 2 + 1];
        iterator_object.iterator_index = index + 1;

        result_value: Value;
        if iterator_object.iterator_kind == 0 { // key+value
            entry_array := allocate_object(vm);
            entry_array.kind = .ARRAY;
            entry_array.prototype = vm.array_prototype;
            array_add(*entry_array.elements, key);
            array_add(*entry_array.elements, value);
            result_value = Value.{ type = .OBJECT, object = entry_array };
        } else if iterator_object.iterator_kind == 1 { // key
            result_value = key;
        } else { // value
            result_value = value;
        }

        return create_iterator_result_object(vm, result_value, false);
    }

    iterator_object.iterated_object = null;
    return create_iterator_result_object(vm, Value.{ type = .UNDEFINED }, true);
}
