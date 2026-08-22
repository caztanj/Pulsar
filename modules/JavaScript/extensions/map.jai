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

map_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor Map requires 'new'");
        return .{};
    }

    ok, proto := get_prototype_from_constructor(vm, this, vm.map_prototype, "Map");
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .MAP;
    object.prototype = proto;

    map_val := Value.{ type = .OBJECT, object = object };

    if arguments.count > 0 && arguments[0].type != .UNDEFINED && arguments[0].type != .NULL {
        populate_map_from_iterable(vm, map_val, arguments[0]);
        if vm.has_exception return .{};
    }

    return map_val;
}

populate_map_from_iterable :: (vm: *Vm, map_val: Value, iterable_val: Value) {
    if iterable_val.type == .UNDEFINED || iterable_val.type == .NULL return;

    found_adder, adder_val := lookup_property(vm, map_val.object, "set");
    if vm.has_exception return;
    if !found_adder || (adder_val.type != .FUNCTION && adder_val.type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: Map.prototype.set is not callable");
        return;
    }

    if iterable_val.type != .OBJECT && iterable_val.type != .ARRAY {
        throw_exception(vm, "TypeError: Iterator value is not an object");
        return;
    }

    iter_obj := iterable_val.object;
    if !iter_obj return;

    if iterable_val.type == .ARRAY || iter_obj.kind == .ARRAY {
        for entry_val: iter_obj.elements {
            if entry_val.type == .EMPTY continue;
            if entry_val.type != .OBJECT && entry_val.type != .ARRAY {
                throw_exception(vm, "TypeError: Iterator value is not an entry object");
                return;
            }
            entry_obj := entry_val.object;
            key: Value = .{ type = .UNDEFINED };
            val: Value = .{ type = .UNDEFINED };
            if entry_obj {
                found0, v0 := lookup_property(vm, entry_obj, "0");
                if vm.has_exception return;
                if found0 key = v0;

                found1, v1 := lookup_property(vm, entry_obj, "1");
                if vm.has_exception return;
                if found1 val = v1;
            }
            call_value(vm, map_val, adder_val, .[key, val]);
            if vm.has_exception return;
        }
        return;
    }

    if iter_obj.kind == .MAP {
        for 0..iter_obj.map_entries.count / 2 - 1 {
            k := iter_obj.map_entries[it * 2];
            v := iter_obj.map_entries[it * 2 + 1];
            call_value(vm, map_val, adder_val, .[k, v]);
            if vm.has_exception return;
        }
        return;
    }

    found_iter, iter_fn := lookup_property(vm, iter_obj, "@@Symbol.iterator");
    if vm.has_exception return;
    if found_iter && (iter_fn.type == .FUNCTION || iter_fn.type == .NATIVE_FUNCTION) {
        iterator := call_value(vm, iterable_val, iter_fn, .[]);
        if vm.has_exception return;
        if iterator.type != .OBJECT && iterator.type != .ARRAY return;

        found_next, next_fn := lookup_property(vm, iterator.object, "next");
        if vm.has_exception return;
        if !found_next || (next_fn.type != .FUNCTION && next_fn.type != .NATIVE_FUNCTION) {
            throw_exception(vm, "TypeError: Iterator next is not callable");
            return;
        }

        while true {
            next_res := call_value(vm, iterator, next_fn, .[]);
            if vm.has_exception return;
            if next_res.type != .OBJECT && next_res.type != .ARRAY {
                throw_exception(vm, "TypeError: Iterator result is not an object");
                return;
            }

            found_done, done_val := lookup_property(vm, next_res.object, "done");
            if vm.has_exception return;
            if found_done && is_truthy(done_val) break;

            found_value, item_val := lookup_property(vm, next_res.object, "value");
            if vm.has_exception return;
            if !found_value || (item_val.type != .OBJECT && item_val.type != .ARRAY) || !item_val.object {
                throw_exception(vm, "TypeError: Iterator value is not an entry object");
                iterator_close(vm, iterator);
                return;
            }

            entry_obj := item_val.object;
            key: Value = .{ type = .UNDEFINED };
            val: Value = .{ type = .UNDEFINED };

            found0, v0 := lookup_property(vm, entry_obj, "0");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return;
            }
            if found0 key = v0;

            found1, v1 := lookup_property(vm, entry_obj, "1");
            if vm.has_exception {
                iterator_close(vm, iterator);
                return;
            }
            if found1 val = v1;

            call_value(vm, map_val, adder_val, .[key, val]);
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

        i := 0;
        while i < object.map_entries.count / 2 {
            arguments: [3] Value = .[
                object.map_entries[i * 2 + 1],
                object.map_entries[i * 2],
                this,
            ];

            call_value(vm, this_argument, callback, arguments);

            if vm.has_exception return .{};

            i += 1;
        }
    }

    return .{ type = .UNDEFINED };
}

create_map_iterator :: (vm: *Vm, map_val: Value, iteration_kind: int) -> Value {
    if map_val.type != .OBJECT || !map_val.object || map_val.object.kind != .MAP {
        throw_exception(vm, "TypeError: Method called on incompatible receiver");
        return .{};
    }

    iter_obj := allocate_object(vm);
    iter_obj.kind = .MAP_ITERATOR;
    iter_obj.prototype = vm.map_iterator_prototype;
    iter_obj.iterated_object = map_val.object;
    iter_obj.iterator_index = 0;
    iter_obj.iterator_kind = iteration_kind;

    return Value.{ type = .OBJECT, object = iter_obj };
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

create_iter_result_object :: (vm: *Vm, value: Value, done: bool) -> Value {
    res := allocate_object(vm);
    res.prototype = vm.object_prototype;
    set_object_property(vm, res, "value", value);
    set_object_property(vm, res, "done", Value.{ type = .BOOLEAN, boolean = done });
    return Value.{ type = .OBJECT, object = res };
}

map_iterator_next :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .MAP_ITERATOR {
        throw_exception(vm, "TypeError: Method Map Iterator.prototype.next called on incompatible receiver");
        return .{};
    }

    iter_obj := this.object;
    map_obj := iter_obj.iterated_object;

    if !map_obj {
        return create_iter_result_object(vm, Value.{ type = .UNDEFINED }, true);
    }

    num_entries := map_obj.map_entries.count / 2;
    index := iter_obj.iterator_index;

    while index < num_entries {
        k := map_obj.map_entries[index * 2];
        v := map_obj.map_entries[index * 2 + 1];
        iter_obj.iterator_index = index + 1;

        result_val: Value;
        if iter_obj.iterator_kind == 0 { // key+value
            arr := allocate_object(vm);
            arr.kind = .ARRAY;
            arr.prototype = vm.array_prototype;
            array_add(*arr.elements, k);
            array_add(*arr.elements, v);
            result_val = Value.{ type = .OBJECT, object = arr };
        } else if iter_obj.iterator_kind == 1 { // key
            result_val = k;
        } else { // value
            result_val = v;
        }

        return create_iter_result_object(vm, result_val, false);
    }

    iter_obj.iterated_object = null;
    return create_iter_result_object(vm, Value.{ type = .UNDEFINED }, true);
}
