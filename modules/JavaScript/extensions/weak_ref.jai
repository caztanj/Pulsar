init_vm_weak_ref :: (vm: *Vm) {
    found, index := get_global_index(vm, "WeakRef");
    if found {
        vm.current_realm.globals[index].type            = .NATIVE_FUNCTION;
        vm.current_realm.globals[index].native_function = weak_ref_constructor;

        constructor_object := allocate_object(vm);
        constructor_object.prototype = vm.function_prototype;
        vm.current_realm.globals[index].object = constructor_object;

        set_object_property(vm, constructor_object, "name",   Value.{ type = .STRING, s = "WeakRef" });
        set_object_property(vm, constructor_object, "length", Value.{ type = .NUMBER, number = 1.0 });

        if !vm.weak_ref_prototype {
            vm.weak_ref_prototype = allocate_object(vm);
            vm.weak_ref_prototype.prototype = vm.object_prototype;
        }

        prototype_value := Value.{ type = .OBJECT, object = vm.weak_ref_prototype };

        set_object_property(vm, vm.weak_ref_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "WeakRef" });

        add_instance_method(vm, vm.weak_ref_prototype, "deref", weak_ref_prototype_deref);

        found_deref, deref_val := lookup_property(vm, vm.weak_ref_prototype, "deref");
        if found_deref && deref_val.type == .NATIVE_FUNCTION && deref_val.object {
            set_object_property(vm, deref_val.object, "length", Value.{ type = .NUMBER, number = 0.0 });
            set_object_property(vm, deref_val.object, "name", Value.{ type = .STRING, s = "deref" });
        }

        add_static_property(vm, constructor_object,       "prototype",   prototype_value);
        add_static_property(vm, vm.weak_ref_prototype,   "constructor", vm.current_realm.globals[index]);
    }
}

weak_ref_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor WeakRef requires 'new'");
        return .{};
    }

    if arguments.count == 0 || !can_be_held_weakly(arguments[0]) {
        throw_exception(vm, "TypeError: WeakRef target must be an object or symbol");
        return .{};
    }

    ok, proto := get_prototype_from_constructor(vm, this, vm.weak_ref_prototype);
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .WEAK_REF;
    object.prototype = proto;

    return .{ type = .OBJECT, object = object };
}

weak_ref_prototype_deref :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_REF {
        throw_exception(vm, "TypeError: WeakRef.prototype.deref called on incompatible receiver");
        return .{};
    }

    return .{ type = .UNDEFINED };
}
