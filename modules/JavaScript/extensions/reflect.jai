init_vm_reflect :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Reflect");
    if !object return;

    add_static_property(vm, object, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Reflect" }, writable = false, enumerable = false, configurable = true);

    add_static_method(vm, object, "construct", reflect_construct);
}

reflect_construct :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 {
        throw_exception(vm, "TypeError: Reflect.construct requires at least 2 arguments");
        return .{};
    }

    target := arguments[0];
    args_list := arguments[1];

    new_target := target;
    if arguments.count >= 3 {
        new_target = arguments[2];
    }

    if !is_constructor(vm, target) {
        throw_exception(vm, "TypeError: Reflect.construct target is not a constructor");
        return .{};
    }

    if !is_constructor(vm, new_target) {
        throw_exception(vm, "TypeError: Reflect.construct newTarget is not a constructor");
        return .{};
    }

    extracted_args: [..] Value;
    extracted_args.allocator = temp;

    if args_list.type == .OBJECT || args_list.type == .ARRAY {
        if args_list.object {
            for args_list.object.elements {
                if it.type != .EMPTY array_add(*extracted_args, it);
            }
        }
    }

    result := call_value(vm, new_target, target, extracted_args, true);

    return result;
}
