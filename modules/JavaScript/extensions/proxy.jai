init_vm_proxy :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Proxy", proxy_constructor, length = 2.0, has_prototype = false, is_constructor = true);
    if !object return;

    add_static_method(vm, object, "revocable", proxy_static_revocable, length = 2.0);
}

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

proxy_revoker_fn :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    fn_obj := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if fn_obj {
        found, proxy_val := lookup_property(vm, fn_obj, "__revocable_proxy");
        if found && proxy_val.type == .OBJECT && proxy_val.object && proxy_val.object.kind == .PROXY {
            set_object_property(vm, proxy_val.object, "target", .{ type = .NULL });
            set_object_property(vm, proxy_val.object, "handler", .{ type = .NULL });
            set_object_property(vm, fn_obj, "__revocable_proxy", .{ type = .NULL });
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

    proxy_obj := allocate_object(vm);
    proxy_obj.kind               = .PROXY;
    proxy_obj.is_callable        = is_callable_value(vm, target);
    proxy_obj.is_not_constructor = !is_constructor(vm, target);
    set_object_property(vm, proxy_obj, "target", target);
    set_object_property(vm, proxy_obj, "handler", handler);

    proxy_val := Value.{ type = .OBJECT, object = proxy_obj };

    revoker_obj := allocate_object(vm);
    revoker_obj.is_not_constructor = true;
    revoker_obj.prototype = vm.function_prototype;
    set_object_property(vm, revoker_obj, "__revocable_proxy", proxy_val);

    set_object_property(vm, revoker_obj, "length", .{ type = .NUMBER, number = 0.0 });
    set_object_property(vm, revoker_obj, "name", .{ type = .STRING, s = "" });
    set_object_property(vm, revoker_obj, "attr_writable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_obj, "attr_enumerable_length", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_obj, "attr_configurable_length", .{ type = .BOOLEAN, boolean = true });
    set_object_property(vm, revoker_obj, "attr_writable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_obj, "attr_enumerable_name", .{ type = .BOOLEAN, boolean = false });
    set_object_property(vm, revoker_obj, "attr_configurable_name", .{ type = .BOOLEAN, boolean = true });

    revoker_val := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = proxy_revoker_fn,
        object          = revoker_obj,
    };

    result_obj := allocate_object(vm);
    set_object_property(vm, result_obj, "proxy", proxy_val);
    set_object_property(vm, result_obj, "revoke", revoker_val);

    return .{ type = .OBJECT, object = result_obj };
}
