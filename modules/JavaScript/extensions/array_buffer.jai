init_vm_array_buffer :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "ArrayBuffer", array_buffer_constructor, *vm.array_buffer_prototype, length = 1.0);
    if object {
        add_instance_method(vm, prototype, "byteLength__getter__",    array_buffer_byte_length_getter);
        add_instance_method(vm, prototype, "resizable__getter__",     array_buffer_resizable_getter);
        add_instance_method(vm, prototype, "maxByteLength__getter__", array_buffer_max_byte_length_getter);
        add_instance_method(vm, prototype, "resize",                  array_buffer_resize);
    }

    detach_found, detach_index := get_global_index(vm, "__detachArrayBuffer__");
    if detach_found {
        vm.current_realm.globals[detach_index].type            = .NATIVE_FUNCTION;
        vm.current_realm.globals[detach_index].native_function = array_buffer_detach;
    }

    sab_object, sab_prototype := add_global_object(vm, "SharedArrayBuffer", shared_array_buffer_constructor, *vm.shared_array_buffer_prototype, length = 1.0);
    if sab_object {
        add_instance_method(vm, sab_prototype, "byteLength__getter__", array_buffer_byte_length_getter);
    }
}

array_buffer_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor ArrayBuffer requires 'new'");
        return .{};
    }

    length := 0;
    if arguments.count > 0 {
        argument := arguments[0];
        length_float := abstract_to_number(vm, argument);

        if vm.has_exception return .{};

        if isnan(length_float) {
            length_float = 0;
        } else if !isinf(length_float) {
            length_float = cast(float64) cast(s64) length_float;
        }

        if length_float < 0 || isinf(length_float) || length_float > 9007199254740991 {
            throw_exception(vm, "RangeError: Invalid ArrayBuffer length");
            return .{};
        }

        length = cast(int) length_float;
    }

    max_length := -1;
    if arguments.count > 1 && arguments[1].type == .OBJECT && arguments[1].object {
        found_max, max_value := lookup_property(vm, arguments[1].object, "maxByteLength");

        if vm.has_exception return .{};

        if found_max && max_value.type != .UNDEFINED {
            max_length_float := abstract_to_number(vm, max_value);

            if vm.has_exception return .{};

            if isnan(max_length_float) {
                max_length_float = 0;
            } else if !isinf(max_length_float) {
                max_length_float = cast(float64) cast(s64) max_length_float;
            }

            if max_length_float < 0 || isinf(max_length_float) || max_length_float > 9007199254740991 {
                throw_exception(vm, "RangeError: Invalid maxByteLength");
                return .{};
            }
            if max_length_float > 2147483647 {
                throw_exception(vm, "RangeError: ArrayBuffer maxByteLength allocation limit exceeded");
                return .{};
            }

            max_length = cast(int) max_length_float;
        }
    }

    if max_length >= 0 && length > max_length {
        throw_exception(vm, "RangeError: ArrayBuffer length is larger than maxByteLength");
        return .{};
    }

    object: *Gc_Object;
    if this.type == .OBJECT {
        object = this.object;
    } else {
        object = allocate_object(vm);
        if this.type == .FUNCTION || this.type == .NATIVE_FUNCTION {
            found, prototype_value := lookup_property(vm, this.object, "prototype");


            if vm.has_exception return .{};
            if prototype_value.type == .OBJECT {
                object.prototype = prototype_value.object;
            } else {
                object.prototype = vm.array_buffer_prototype;
            }
        } else {
            object.prototype = vm.array_buffer_prototype;
        }
    }

    object.kind = .ARRAY_BUFFER;

    if length > 2147483647 {
        throw_exception(vm, "RangeError: ArrayBuffer allocation limit exceeded");
        return .{};
    }

    data_pointer := alloc(length);
    memset(data_pointer, 0, length);

    s: string;
    s.data = data_pointer;
    s.count = length;

    object.primitive_value = .{ type = .STRING, s = s };

    if max_length >= 0 array_add(*object.elements, .{ type = .NUMBER, number = cast(float64) max_length });

    return .{ type = .OBJECT, object = object };
}

array_buffer_byte_length_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || (this.object.kind != .ARRAY_BUFFER && this.object.kind != .SHARED_ARRAY_BUFFER) {
        throw_exception(vm, "TypeError: get byteLength called on incompatible receiver");
        return .{};
    }

    if this.object.is_detached return .{ type = .NUMBER, number = 0 };

    return .{ type = .NUMBER, number = cast(float64) this.object.primitive_value.s.count };
}

shared_array_buffer_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor SharedArrayBuffer requires 'new'");
        return .{};
    }

    length := 0;
    if arguments.count > 0 {
        argument := arguments[0];
        length_float := abstract_to_number(vm, argument);

        if vm.has_exception return .{};

        if isnan(length_float) {
            length_float = 0;
        } else if !isinf(length_float) {
            length_float = cast(float64) cast(s64) length_float;
        }

        if length_float < 0 || isinf(length_float) || length_float > 9007199254740991 {
            throw_exception(vm, "RangeError: Invalid SharedArrayBuffer length");
            return .{};
        }

        length = cast(int) length_float;
    }

    if length > 2147483647 {
        throw_exception(vm, "RangeError: SharedArrayBuffer allocation limit exceeded");
        return .{};
    }

    object: *Gc_Object;
    if this.type == .OBJECT {
        object = this.object;
    } else {
        object = allocate_object(vm);
        if this.type == .FUNCTION || this.type == .NATIVE_FUNCTION {
            found, prototype_value := lookup_property(vm, this.object, "prototype");

            if vm.has_exception return .{};

            if prototype_value.type == .OBJECT {
                object.prototype = prototype_value.object;
            } else {
                object.prototype = vm.shared_array_buffer_prototype;
            }
        } else {
            object.prototype = vm.shared_array_buffer_prototype;
        }
    }

    object.kind = .SHARED_ARRAY_BUFFER;

    data_pointer := alloc(length);
    memset(data_pointer, 0, length);

    s: string;
    s.data = data_pointer;
    s.count = length;

    object.primitive_value = .{ type = .STRING, s = s };

    return .{ type = .OBJECT, object = object };
}

array_buffer_detach :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 || arguments[0].type != .OBJECT || arguments[0].object == null {
        throw_exception(vm, "TypeError: detachArrayBuffer requires an ArrayBuffer argument");
        return .{};
    }

    buffer_object := arguments[0].object;

    if is_typed_array(buffer_object.kind) {
        if buffer_object.viewed_array_buffer buffer_object = buffer_object.viewed_array_buffer;
    }

    if buffer_object.kind != .ARRAY_BUFFER {
        throw_exception(vm, "TypeError: detachArrayBuffer requires an ArrayBuffer argument");
        return .{};
    }

    buffer_object.is_detached             = true;
    buffer_object.primitive_value.s.data  = null;
    buffer_object.primitive_value.s.count = 0;

    return .{ type = .UNDEFINED };
}

array_buffer_resizable_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .ARRAY_BUFFER {
        throw_exception(vm, "TypeError: get resizable called on incompatible receiver");
        return .{};
    }

    is_resizable := this.object.elements.count > 0;

    return .{ type = .BOOLEAN, boolean = is_resizable };
}

array_buffer_max_byte_length_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || (this.object.kind != .ARRAY_BUFFER && this.object.kind != .SHARED_ARRAY_BUFFER) {
        throw_exception(vm, "TypeError: get maxByteLength called on incompatible receiver");
        return .{};
    }

    if this.object.is_detached return .{ type = .NUMBER, number = 0 };

    if this.object.elements.count > 0 {
        return this.object.elements[0];
    }

    return .{ type = .NUMBER, number = cast(float64) this.object.primitive_value.s.count };
}

array_buffer_resize :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .ARRAY_BUFFER {
        throw_exception(vm, "TypeError: ArrayBuffer.prototype.resize called on incompatible receiver");
        return .{};
    }

    if this.object.elements.count == 0 {
        throw_exception(vm, "TypeError: ArrayBuffer is not resizable");
        return .{};
    }

    if arguments.count == 0 {
        throw_exception(vm, "RangeError: Invalid ArrayBuffer length");
        return .{};
    }

    new_length_float := abstract_to_number(vm, arguments[0]);
    if vm.has_exception return .{};

    if isnan(new_length_float) {
        new_length_float = 0;
    } else if !isinf(new_length_float) {
        new_length_float = cast(float64) cast(s64) new_length_float;
    }

    if new_length_float < 0 || isinf(new_length_float) || new_length_float > 9007199254740991 {
        throw_exception(vm, "RangeError: Invalid ArrayBuffer length");
        return .{};
    }

    new_length := cast(int) new_length_float;

    if this.object.is_detached {
        throw_exception(vm, "TypeError: ArrayBuffer is detached");
        return .{};
    }

    max_length := cast(int) this.object.elements[0].number;
    if new_length > max_length {
        throw_exception(vm, "RangeError: ArrayBuffer length exceeds maxByteLength");
        return .{};
    }

    old_length := this.object.primitive_value.s.count;
    old_pointer := this.object.primitive_value.s.data;

    new_pointer := alloc(new_length);

    if old_pointer && old_length > 0 {
        copy_length := ifx old_length < new_length then old_length else new_length;
        memcpy(new_pointer, old_pointer, copy_length);
    }

    if new_length > old_length memset(new_pointer + old_length, 0, new_length - old_length);

    if old_pointer free(old_pointer);

    this.object.primitive_value.s.data = new_pointer;
    this.object.primitive_value.s.count = new_length;

    return .{ type = .UNDEFINED };
}
