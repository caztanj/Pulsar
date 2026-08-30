#scope_module

init_vm_disposable_stack :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "DisposableStack", disposable_stack_constructor, *vm.disposable_stack_prototype, length = 0.0);
    if !object return;

    async_object, async_prototype := add_global_object(vm, "AsyncDisposableStack", async_disposable_stack_constructor, *vm.async_disposable_stack_prototype, length = 0.0);
}

#scope_file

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
