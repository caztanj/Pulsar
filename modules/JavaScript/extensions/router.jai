init_vm_router :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "HttpRouter", router_constructor_javascript, length = 0.0);
    if !object return;

    add_instance_method(vm, prototype, "get",     router_get_javascript);
    add_instance_method(vm, prototype, "post",    router_post_javascript);
    add_instance_method(vm, prototype, "put",     router_put_javascript);
    add_instance_method(vm, prototype, "delete",  router_delete_javascript);
    add_instance_method(vm, prototype, "patch",   router_patch_javascript);
    add_instance_method(vm, prototype, "head",    router_head_javascript);
    add_instance_method(vm, prototype, "options", router_options_javascript);
    add_instance_method(vm, prototype, "connect", router_connect_javascript);
    add_instance_method(vm, prototype, "trace",   router_trace_javascript);
    add_instance_method(vm, prototype, "handle",  router_handle_javascript);
}

router_constructor_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new return .{};

    routes_array := allocate_object(vm);
    routes_array.kind      = .ARRAY;
    routes_array.prototype = vm.array_prototype;

    set_object_property(vm, this.object, "_routes", .{ type = .OBJECT, object = routes_array });

    return this;
}

router_add_route :: (vm: *Vm, this: Value, method: string, path: string, handler: Value) {
    found, routes_value := lookup_property(vm, this.object, "_routes");
    if !found || routes_value.type != .OBJECT || routes_value.object.kind != .ARRAY return;

    route_object := allocate_object(vm);

    method_string := copy_string(method);
    path_string := copy_string(path);

    table_set(*vm.allocated_strings, method_string.data, .{ s = method_string, marked = false });
    table_set(*vm.allocated_strings, path_string.data, .{ s = path_string, marked = false });

    set_object_property(vm, route_object, "method",  .{ type = .STRING, s = method_string });
    set_object_property(vm, route_object, "path",    .{ type = .STRING, s = path_string });
    set_object_property(vm, route_object, "handler", handler);

    array_add(*routes_value.object.elements, .{ type = .OBJECT, object = route_object });
}

router_get_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "GET", arguments[0].s, arguments[1]);

    return .{};
}

router_post_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "POST", arguments[0].s, arguments[1]);

    return .{};
}

router_put_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "PUT", arguments[0].s, arguments[1]);

    return .{};
}

router_delete_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "DELETE", arguments[0].s, arguments[1]);

    return .{};
}

router_patch_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "PATCH", arguments[0].s, arguments[1]);

    return .{};
}

router_head_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "HEAD", arguments[0].s, arguments[1]);

    return .{};
}

router_options_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "OPTIONS", arguments[0].s, arguments[1]);

    return .{};
}

router_connect_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "CONNECT", arguments[0].s, arguments[1]);

    return .{};
}

router_trace_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 return .{};

    router_add_route(vm, this, "TRACE", arguments[0].s, arguments[1]);

    return .{};
}

router_handle_javascript :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 1 return .{};

    javascript_request := arguments[0];

    if javascript_request.type != .OBJECT return .{};

    found_uri, uri_value       := lookup_property(vm, javascript_request.object, "uri");
    found_method, method_value := lookup_property(vm, javascript_request.object, "method");
    if !found_uri || !found_method return .{};

    uri    := uri_value.s;
    method := method_value.s;

    found_routes, routes_value := lookup_property(vm, this.object, "_routes");
    if !found_routes || routes_value.type != .OBJECT || routes_value.object.kind != .ARRAY return .{};

    routes := routes_value.object;

    best_glob_match_count := -1;
    best_handler: Value;

    for routes.elements {
        if it.type != .OBJECT continue;
        route := it.object;

        _, request_method_value := lookup_property(vm, route, "method");
        if request_method_value.s != method continue;

        _, request_path_value := lookup_property(vm, route, "path");
        request_path := request_path_value.s;

        if request_path == "*" && best_glob_match_count < 0 {
            _, handler_value := lookup_property(vm, route, "handler");

            best_handler          = handler_value;
            best_glob_match_count = 0;
        }

        if ends_with(request_path, "*") {
            prefix := slice(request_path, 0, request_path.count - 1);

            if starts_with(uri, prefix) && prefix.count > best_glob_match_count {
                _, handler_value := lookup_property(vm, route, "handler");

                best_handler          = handler_value;
                best_glob_match_count = prefix.count;
            }
        }

        if request_path == uri {
            _, handler_value := lookup_property(vm, route, "handler");

            arguments: [1] Value = .[javascript_request];

            return call_value(vm, .{}, handler_value, arguments);
        }
    }

    if best_glob_match_count >= 0 {
        arguments: [1] Value = .[javascript_request];

        return call_value(vm, .{}, best_handler, arguments);
    }

    return .{ type = .NULL };
}