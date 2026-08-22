init_vm_iterator :: (vm: *Vm) {
    already_initialized := (vm.iterator_prototype != null);
    if !vm.iterator_prototype {
        vm.iterator_prototype = allocate_object(vm);
        vm.iterator_prototype.prototype = vm.object_prototype;
    }

    object, prototype := add_global_object(vm, "Iterator", iterator_constructor, *vm.iterator_prototype, length = 0.0);
    if !object return;

    if !already_initialized {
        delete_property(vm, prototype, "constructor");

        add_iterator_accessor(vm, prototype, "constructor", iterator_prototype_constructor_getter, iterator_prototype_constructor_setter);
        add_iterator_accessor(vm, prototype, "@@Symbol.toStringTag", iterator_prototype_to_string_tag_getter, iterator_prototype_to_string_tag_setter);

        add_instance_method(vm, prototype, "@@Symbol.iterator", iterator_prototype_iterator, length = 0.0);
        found_iter, iter_val := lookup_property(vm, prototype, "@@Symbol.iterator");
        if found_iter && iter_val.type == .NATIVE_FUNCTION && iter_val.object {
            set_object_property(vm, iter_val.object, "name", Value.{ type = .STRING, s = "[Symbol.iterator]" });
        }
    }

    add_static_method(vm, object, "from",   iterator_from,   length = 1.0);
    add_static_method(vm, object, "concat", iterator_concat, length = 0.0);
}

add_iterator_accessor :: (vm: *Vm, object: *Gc_Object, name: string, getter: Native_Function, setter: Native_Function = null) {
    if getter {
        getter_obj := allocate_object(vm);
        getter_obj.prototype = vm.function_prototype;
        getter_obj.is_not_constructor = true;
        clean_name := name;
        if starts_with(clean_name, "@@Symbol.") clean_name = tprint("[%]", advance(clean_name, 2));
        set_object_property(vm, getter_obj, "name", .{ type = .STRING, s = tprint("get %", clean_name) });
        set_object_property(vm, getter_obj, "length", .{ type = .NUMBER, number = 0.0 });
        getter_val := Value.{ type = .NATIVE_FUNCTION, native_function = getter, object = getter_obj };
        set_object_property(vm, object, tprint("%__getter__", name), getter_val);
    }

    if setter {
        setter_obj := allocate_object(vm);
        setter_obj.prototype = vm.function_prototype;
        setter_obj.is_not_constructor = true;
        clean_name := name;
        if starts_with(clean_name, "@@Symbol.") clean_name = tprint("[%]", advance(clean_name, 2));
        set_object_property(vm, setter_obj, "name", .{ type = .STRING, s = tprint("set %", clean_name) });
        set_object_property(vm, setter_obj, "length", .{ type = .NUMBER, number = 1.0 });
        setter_val := Value.{ type = .NATIVE_FUNCTION, native_function = setter, object = setter_obj };
        set_object_property(vm, object, tprint("%__setter__", name), setter_val);
    }
}

set_own_data_property :: (vm: *Vm, object: *Gc_Object, name: string, value: Value) {
    if !object.shape object.shape = vm.root_shape;

    offset, found := shape_lookup_property(object.shape, name, -1);
    if !found {
        new_shape, new_offset := transition_shape(vm, object.shape, name);
        object.shape = new_shape;
        offset       = new_offset;
    }

    while object.fields.count <= offset array_add(*object.fields, .{});

    object.fields[offset] = value;
    write_barrier(vm, object, value);
}

setter_that_ignores_prototype_properties :: (vm: *Vm, this: Value, home: *Gc_Object, p: string, v: Value) {
    if (this.type != .OBJECT && this.type != .ARRAY && this.type != .FUNCTION && this.type != .NATIVE_FUNCTION) || !this.object {
        throw_exception(vm, "TypeError: Receiver is not an object");
        return;
    }

    if this.object == home {
        throw_exception(vm, "TypeError: Cannot set property on prototype");
        return;
    }

    has_own := false;
    if this.object.shape {
        offset, found := shape_lookup_property(this.object.shape, p, -1);
        if found && offset < this.object.fields.count && this.object.fields[offset].type != .EMPTY {
            has_own = true;
        }
    }

    if has_own {
        set_object_property(vm, this.object, p, v);
    } else {
        set_own_data_property(vm, this.object, p, v);
    }
}

iterator_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Iterator cannot be called as a function");
        return .{};
    }

    if this.type == .OBJECT && this.object {
        if this.object == vm.current_native_callee.object || this.object.prototype == vm.iterator_prototype {
            throw_exception(vm, "TypeError: Iterator is an abstract class and cannot be constructed directly");
            return .{};
        }
    } else if this.type == .NATIVE_FUNCTION || this.type == .FUNCTION {
        if this.object == vm.current_native_callee.object {
            throw_exception(vm, "TypeError: Iterator is an abstract class and cannot be constructed directly");
            return .{};
        }

        success, proto := get_prototype_from_constructor(vm, this, vm.iterator_prototype, "Iterator");
        if !success return .{};
        obj := allocate_object(vm);
        obj.prototype = proto;
        return .{ type = .OBJECT, object = obj };
    }

    throw_exception(vm, "TypeError: Iterator is an abstract class and cannot be constructed directly");
    return .{};
}

iterator_prototype_constructor_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    found, index := get_global_index(vm, "Iterator");
    if found && index < vm.current_realm.globals.count {
        return vm.current_realm.globals[index];
    }
    return .{ type = .UNDEFINED };
}

iterator_prototype_constructor_setter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    v := ifx arguments.count > 0 then arguments[0] else Value.{ type = .UNDEFINED };
    setter_that_ignores_prototype_properties(vm, this, vm.iterator_prototype, "constructor", v);
    return .{ type = .UNDEFINED };
}

iterator_prototype_to_string_tag_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return .{ type = .STRING, s = "Iterator" };
}

iterator_prototype_to_string_tag_setter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    v := ifx arguments.count > 0 then arguments[0] else Value.{ type = .UNDEFINED };
    setter_that_ignores_prototype_properties(vm, this, vm.iterator_prototype, "@@Symbol.toStringTag", v);
    return .{ type = .UNDEFINED };
}

iterator_prototype_iterator :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return this;
}

iterator_from :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 {
        throw_exception(vm, "TypeError: Iterator.from requires at least 1 argument");
        return .{};
    }
    return .{};
}

iterator_concat :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return .{};
}
