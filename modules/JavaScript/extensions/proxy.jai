#scope_module

init_vm_proxy :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Proxy", proxy_constructor, length = 2.0, has_prototype = false, is_constructor = true);
    if !object return;

    add_static_method(vm, object, "revocable", proxy_static_revocable, length = 2.0);
}

#scope_file

proxy_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor Proxy requires 'new'");
        return .{};
    }

    if arguments.count < 2 {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as target or handler");
        return .{};
    }

    target := arguments[0];
    handler := arguments[1];

    if target.type != .OBJECT && target.type != .FUNCTION && target.type != .NATIVE_FUNCTION && target.type != .ARRAY && target.type != .GENERATOR {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as target");
        return .{};
    }

    if handler.type != .OBJECT && handler.type != .FUNCTION && handler.type != .NATIVE_FUNCTION && handler.type != .ARRAY && handler.type != .GENERATOR {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as handler");
        return .{};
    }

    object := allocate_object(vm);
    object.kind               = .PROXY;
    object.is_callable        = is_callable_value(vm, target);
    object.is_not_constructor = !is_constructor(vm, target);

    set_object_property(vm, object, "target", target);
    set_object_property(vm, object, "handler", handler);

    return .{ type = .OBJECT, object = object };
}

proxy_revoker_function :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object {
        found, proxy_value := lookup_property(vm, function_object, "__revocable_proxy");
        if found && proxy_value.type == .OBJECT && proxy_value.object && proxy_value.object.kind == .PROXY {
            set_object_property(vm, proxy_value.object, "target", .{ type = .NULL });
            set_object_property(vm, proxy_value.object, "handler", .{ type = .NULL });
            set_object_property(vm, function_object, "__revocable_proxy", .{ type = .NULL });
        }
    }
    return .{};
}

proxy_static_revocable :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as target or handler");
        return .{};
    }

    target := arguments[0];
    handler := arguments[1];

    if target.type != .OBJECT && target.type != .FUNCTION && target.type != .NATIVE_FUNCTION && target.type != .ARRAY && target.type != .GENERATOR {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as target");
        return .{};
    }

    if handler.type != .OBJECT && handler.type != .FUNCTION && handler.type != .NATIVE_FUNCTION && handler.type != .ARRAY && handler.type != .GENERATOR {
        throw_exception(vm, "TypeError: Cannot create proxy with a non-object as handler");
        return .{};
    }

    proxy_object := allocate_object(vm);
    proxy_object.kind               = .PROXY;
    proxy_object.is_callable        = is_callable_value(vm, target);
    proxy_object.is_not_constructor = !is_constructor(vm, target);
    set_object_property(vm, proxy_object, "target", target);
    set_object_property(vm, proxy_object, "handler", handler);

    proxy_value := Value.{ type = .OBJECT, object = proxy_object };

    revoker_object := allocate_object(vm);
    revoker_object.is_not_constructor = true;
    revoker_object.prototype = vm.function_prototype;
    set_object_property(vm, revoker_object, "__revocable_proxy", proxy_value);

    set_object_property(vm, revoker_object, "length", .{ type = .NUMBER, number = 0.0 });
    set_object_property(vm, revoker_object, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, revoker_object, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_object, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_object, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, revoker_object, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_object, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_object, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    revoker_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = proxy_revoker_function,
        object          = revoker_object,
    };

    result_object := allocate_object(vm);
    set_object_property(vm, result_object, "proxy", proxy_value);
    set_object_property(vm, result_object, "revoke", revoker_value);

    return .{ type = .OBJECT, object = result_object };
}
