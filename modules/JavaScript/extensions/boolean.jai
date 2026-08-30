#scope_module

init_vm_boolean :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Boolean", boolean_constructor, *vm.boolean_prototype, length = 1.0);
    if !object return;

    prototype.kind = .BOOLEAN_WRAPPER;
    prototype.primitive_value = .{ type = .BOOLEAN, boolean = false };

    add_instance_method(vm, prototype, "toString", boolean_to_string);
    add_instance_method(vm, prototype, "valueOf",  boolean_value_of);
}

#scope_file

boolean_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    result_boolean := false;

    if arguments.count > 0 result_boolean = is_truthy(arguments[0]);

    if is_new {
        object := allocate_object(vm);

        object.kind             = .BOOLEAN_WRAPPER;
        object.primitive_value  = .{ type = .BOOLEAN, boolean = result_boolean };
        object.prototype        = vm.boolean_prototype;

        return .{ type = .OBJECT, object = object };
    }

    return .{ type = .BOOLEAN, boolean = result_boolean };
}

boolean_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    value := false;

    if this.type == .OBJECT && this.object.kind == .BOOLEAN_WRAPPER value = this.object.primitive_value.boolean;
    else if this.type == .BOOLEAN                                   value = this.boolean;

    return .{ type = .STRING, s = ifx value "true" else "false" };
}

boolean_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.kind == .BOOLEAN_WRAPPER return this.object.primitive_value;

    return this;
}
