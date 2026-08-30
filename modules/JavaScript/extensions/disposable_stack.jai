#scope_module

init_vm_disposable_stack :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "DisposableStack", disposable_stack_constructor, *vm.disposable_stack_prototype, length = 0.0);
    if !object return;

    async_object, async_prototype := add_global_object(vm, "AsyncDisposableStack", async_disposable_stack_constructor, *vm.async_disposable_stack_prototype, length = 0.0);
}

get_prototype_from_constructor :: (vm: *Vm, new_target: Value, default_prototype: *Gc_Object, intrinsic_name: string = "") -> (success: bool, prototype: *Gc_Object) {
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

        if intrinsic_name.count > 0 {
            target_realm := ifx new_target_object.realm then new_target_object.realm else vm.current_realm;
            if target_realm {
                found_global, global_index := get_global_index(vm, intrinsic_name);
                if found_global && global_index < target_realm.globals.count && target_realm.globals[global_index].type != .EMPTY {
                    constructor_value := target_realm.globals[global_index];
                    if (constructor_value.type == .OBJECT || constructor_value.type == .FUNCTION || constructor_value.type == .NATIVE_FUNCTION) && constructor_value.object {
                        found_constructor_prototype, constructor_prototype_value := lookup_property(vm, constructor_value.object, "prototype");
                        if found_constructor_prototype && (constructor_prototype_value.type == .OBJECT || constructor_prototype_value.type == .ARRAY) && constructor_prototype_value.object {
                            return true, constructor_prototype_value.object;
                        }
                    }
                }
            }
        }
    }

    return true, default_prototype;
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
