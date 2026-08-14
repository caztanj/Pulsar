init_vm_finalization_registry :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "FinalizationRegistry", finalization_registry_constructor, *vm.finalization_registry_prototype, length = 1.0);
    if !object return;

    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "FinalizationRegistry" });

    add_instance_method(vm, prototype, "register", finalization_registry_prototype_register);
    add_instance_method(vm, prototype, "unregister", finalization_registry_prototype_unregister);

    found_reg, reg_val := lookup_property(vm, prototype, "register");
    if found_reg && reg_val.type == .NATIVE_FUNCTION && reg_val.object {
        set_object_property(vm, reg_val.object, "length", Value.{ type = .NUMBER, number = 2.0 });
        set_object_property(vm, reg_val.object, "name", Value.{ type = .STRING, s = "register" });
    }

    found_unreg, unreg_val := lookup_property(vm, prototype, "unregister");
    if found_unreg && unreg_val.type == .NATIVE_FUNCTION && unreg_val.object {
        set_object_property(vm, unreg_val.object, "length", Value.{ type = .NUMBER, number = 1.0 });
        set_object_property(vm, unreg_val.object, "name", Value.{ type = .STRING, s = "unregister" });
    }
}

can_be_held_weakly :: (val: Value) -> bool {
    if val.type == .OBJECT || val.type == .ARRAY || val.type == .FUNCTION || val.type == .NATIVE_FUNCTION || val.type == .SYMBOL || val.type == .GENERATOR {
        return true;
    }
    return false;
}

finalization_registry_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor FinalizationRegistry requires 'new'");
        return .{};
    }

    if arguments.count == 0 || (arguments[0].type != .FUNCTION && arguments[0].type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: FinalizationRegistry cleanupCallback must be a function");
        return .{};
    }

    ok, proto := get_prototype_from_constructor(vm, this, vm.finalization_registry_prototype);
    if !ok return .{};

    object := allocate_object(vm);
    object.kind = .FINALIZATION_REGISTRY;
    object.prototype = proto;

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
