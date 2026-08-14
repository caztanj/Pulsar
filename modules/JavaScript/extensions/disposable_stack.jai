init_vm_disposable_stack :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "DisposableStack", disposable_stack_constructor, *vm.disposable_stack_prototype, length = 0.0);
    if !object return;

    async_object, async_prototype := add_global_object(vm, "AsyncDisposableStack", async_disposable_stack_constructor, *vm.async_disposable_stack_prototype, length = 0.0);
}

get_prototype_from_constructor :: (vm: *Vm, new_target: Value, default_prototype: *Gc_Object) -> (success: bool, prototype: *Gc_Object) {
    new_target_object: *Gc_Object;

    if new_target.type == .OBJECT || new_target.type == .FUNCTION || new_target.type == .NATIVE_FUNCTION {
        new_target_object = new_target.object;
    }

    if new_target_object {
        found, prototype_value := lookup_property(vm, new_target_object, "prototype");

        if vm.has_exception return false, null;

        if found && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) && prototype_value.object {
            return true, prototype_value.object;
        }
    }

    return true, default_prototype;
}

disposable_stack_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor DisposableStack requires 'new'");
        return .{};
    }

    success, prototype := get_prototype_from_constructor(vm, this, vm.disposable_stack_prototype);
    if !success return .{};

    object := allocate_object(vm);
    object.prototype = prototype;

    return .{ type = .OBJECT, object = object };
}

async_disposable_stack_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor AsyncDisposableStack requires 'new'");
        return .{};
    }

    success, prototype := get_prototype_from_constructor(vm, this, vm.async_disposable_stack_prototype);
    if !success return .{};

    object := allocate_object(vm);
    object.prototype = prototype;

    return .{ type = .OBJECT, object = object };
}
