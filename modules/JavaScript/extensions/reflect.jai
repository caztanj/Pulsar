#scope_module

init_vm_reflect :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Reflect");
    if !object return;

    add_static_property(vm, object, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Reflect" }, writable = false, enumerable = false, configurable = true);

    add_static_method(vm, object, "construct", reflect_construct);
}

#scope_file

reflect_construct :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 2 {
        throw_exception(vm, "TypeError: Reflect.construct requires at least 2 arguments");
        return .{};
    }

    target := arguments[0];
    arguments_list := arguments[1];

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

    extracted_arguments: [..] Value;
    extracted_arguments.allocator = temp;

    if arguments_list.type == .OBJECT || arguments_list.type == .ARRAY {
        if arguments_list.object {
            for arguments_list.object.elements {
                if it.type != .EMPTY array_add(*extracted_arguments, it);
            }
        }
    }

    result := call_value(vm, new_target, target, extracted_arguments, true);

    return result;
}
