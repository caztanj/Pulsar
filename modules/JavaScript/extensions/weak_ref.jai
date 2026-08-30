#scope_module

init_vm_weak_ref :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "WeakRef", weak_ref_constructor, *vm.weak_ref_prototype, length = 1.0);
    if !object return;

    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "WeakRef" });

    add_instance_method(vm, prototype, "deref", weak_ref_prototype_deref);

    found_deref, deref_value := lookup_property(vm, prototype, "deref");
    if found_deref && deref_value.type == .NATIVE_FUNCTION && deref_value.object {
        set_object_property(vm, deref_value.object, "length", Value.{ type = .NUMBER, number = 0.0 });
        set_object_property(vm, deref_value.object, "name", Value.{ type = .STRING, s = "deref" });
    }
}

#scope_file

weak_ref_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor WeakRef requires 'new'");
        return .{};
    }

    if arguments.count == 0 || !can_be_held_weakly(arguments[0]) {
        throw_exception(vm, "TypeError: WeakRef target must be an object or symbol");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.weak_ref_prototype);
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .WEAK_REF;
    object.prototype = prototype;

    return .{ type = .OBJECT, object = object };
}

weak_ref_prototype_deref :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .WEAK_REF {
        throw_exception(vm, "TypeError: WeakRef.prototype.deref called on incompatible receiver");
        return .{};
    }

    return .{ type = .UNDEFINED };
}
