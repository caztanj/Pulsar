#scope_module

init_vm_finalization_registry :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "FinalizationRegistry", finalization_registry_constructor, *vm.finalization_registry_prototype, length = 1.0);
    if !object return;

    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "FinalizationRegistry" });

    add_instance_method(vm, prototype, "register", finalization_registry_prototype_register);
    add_instance_method(vm, prototype, "unregister", finalization_registry_prototype_unregister);

    found_register, register_value := lookup_property(vm, prototype, "register");
    if found_register && register_value.type == .NATIVE_FUNCTION && register_value.object {
        set_object_property(vm, register_value.object, "length", Value.{ type = .NUMBER, number = 2.0 });
        set_object_property(vm, register_value.object, "name", Value.{ type = .STRING, s = "register" });
    }

    found_unregister, unregister_value := lookup_property(vm, prototype, "unregister");
    if found_unregister && unregister_value.type == .NATIVE_FUNCTION && unregister_value.object {
        set_object_property(vm, unregister_value.object, "length", Value.{ type = .NUMBER, number = 1.0 });
        set_object_property(vm, unregister_value.object, "name", Value.{ type = .STRING, s = "unregister" });
    }
}

can_be_held_weakly :: (value: Value) -> bool {
    if value.type == .OBJECT || value.type == .ARRAY || value.type == .FUNCTION || value.type == .NATIVE_FUNCTION || value.type == .SYMBOL || value.type == .GENERATOR {
        return true;
    }
    return false;
}

#scope_file

finalization_registry_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor FinalizationRegistry requires 'new'");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: FinalizationRegistry cleanupCallback must be a function");
        return .{};
    }

    ok, prototype := get_prototype_from_constructor(vm, this, vm.finalization_registry_prototype);
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .FINALIZATION_REGISTRY;
    object.prototype = prototype;

    return .{ type = .OBJECT, object = object };
}

finalization_registry_prototype_register :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .FINALIZATION_REGISTRY {
        throw_exception(vm, "TypeError: FinalizationRegistry.prototype.register called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        throw_exception(vm, "TypeError: FinalizationRegistry.prototype.register target must be an object or symbol");
        return .{};
    }

    if arguments.count >= 3 && arguments[2].type != .UNDEFINED && !can_be_held_weakly(arguments[2]) {
        throw_exception(vm, "TypeError: FinalizationRegistry.prototype.register unregisterToken must be an object or symbol");
        return .{};
    }

    return .{ type = .UNDEFINED };
}

finalization_registry_prototype_unregister :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || !this.object || this.object.kind != .FINALIZATION_REGISTRY {
        throw_exception(vm, "TypeError: FinalizationRegistry.prototype.unregister called on incompatible receiver");
        return .{};
    }

    if arguments.count < 1 || !can_be_held_weakly(arguments[0]) {
        throw_exception(vm, "TypeError: FinalizationRegistry.prototype.unregister unregisterToken must be an object or symbol");
        return .{};
    }

    return .{ type = .BOOLEAN, boolean = false };
}
