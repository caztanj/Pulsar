#assert EXTENSIONS & .ARRAY_BUFFER;

#scope_module

init_vm_data_view :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "DataView", data_view_constructor, *vm.data_view_prototype, length = 1.0);
    if !object return;

    add_instance_method(vm, prototype, "buffer__getter__",     data_view_buffer_getter);
    add_instance_method(vm, prototype, "byteLength__getter__", data_view_byte_length_getter);
    add_instance_method(vm, prototype, "byteOffset__getter__", data_view_byte_offset_getter);
    add_instance_method(vm, prototype, "getUint8",             data_view_get_uint8);
}

#scope_file

abstract_to_index :: (vm: *Vm, value: Value, error_message: string) -> int, error: bool {
    if value.type == .UNDEFINED return 0, false;

    number := abstract_to_number(vm, value);
    if vm.has_exception return 0, true;

    if isnan(number) return 0, false;

    if isinf(number) || number > 9007199254740991.0 {
        throw_exception(vm, error_message);
        return 0, true;
    }

    integer_index := cast(float64) cast(s64) number;

    if integer_index < 0.0 {
        throw_exception(vm, error_message);
        return 0, true;
    }

    return xx integer_index, false;
}

data_view_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if !is_new {
        throw_exception(vm, "TypeError: Constructor DataView requires 'new'");
        return .{};
    }

    if arguments.count < 1 || arguments[0].type != .OBJECT || (arguments[0].object.kind != .ARRAY_BUFFER && arguments[0].object.kind != .SHARED_ARRAY_BUFFER) {
        throw_exception(vm, "TypeError: DataView constructor requires an ArrayBuffer or SharedArrayBuffer");
        return .{};
    }

    buffer_object := arguments[0].object;

    byte_offset     := 0;
    has_byte_length := false;
    byte_length     := 0;

    if arguments.count > 1 && arguments[1].type != .UNDEFINED {
        offset_value, error := abstract_to_index(vm, arguments[1], "RangeError: Invalid DataView byteOffset");
        if error return .{};

        byte_offset = offset_value;
    }

    if buffer_object.is_detached {
        throw_exception(vm, "TypeError: Cannot construct DataView with detached ArrayBuffer");
        return .{};
    }

    buffer_length := buffer_object.primitive_value.s.count;

    if byte_offset > buffer_length {
        throw_exception(vm, "RangeError: DataView byteOffset out of bounds");
        return .{};
    }

    if arguments.count > 2 && arguments[2].type != .UNDEFINED {
        has_byte_length = true;

        length_value, error := abstract_to_index(vm, arguments[2], "RangeError: Invalid DataView byteLength");
        if error return .{};

        byte_length = length_value;

        if byte_offset + byte_length > buffer_length {
            throw_exception(vm, "RangeError: DataView length exceeds ArrayBuffer length");
            return .{};
        }
    } else {
        has_byte_length = false;
        byte_length     = buffer_length - byte_offset;
    }

    object: *Gc_Object;

    if this.type == .OBJECT {
        object = this.object;
    } else {
        object = allocate_object(vm);
        if this.type == .FUNCTION || this.type == .NATIVE_FUNCTION {
            found, prototype_value := lookup_property(vm, this.object, "prototype");

            if vm.has_exception return .{};

            if prototype_value.type == .OBJECT object.prototype = prototype_value.object;
            else                               object.prototype = vm.data_view_prototype;
        } else {
            object.prototype = vm.data_view_prototype;
        }
    }

    if buffer_object.is_detached {
        throw_exception(vm, "TypeError: Cannot construct DataView with detached ArrayBuffer");
        return .{};
    }

    current_buffer_length := buffer_object.primitive_value.s.count;
    if byte_offset > current_buffer_length {
        throw_exception(vm, "RangeError: DataView byteOffset out of bounds");
        return .{};
    }

    if has_byte_length {
        if byte_offset + byte_length > current_buffer_length {
            throw_exception(vm, "RangeError: DataView length exceeds ArrayBuffer length");
            return .{};
        }
    }

    object.kind = .DATA_VIEW;
    object.viewed_array_buffer = buffer_object;

    array_add(*object.elements, arguments[0]);
    array_add(*object.elements, .{ type = .NUMBER, number = cast(float64) byte_offset });

    if has_byte_length array_add(*object.elements, .{ type = .NUMBER, number = cast(float64) byte_length });
    else               array_add(*object.elements, .{ type = .UNDEFINED });

    return .{ type = .OBJECT, object = object };
}

data_view_buffer_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .DATA_VIEW {
        throw_exception(vm, "TypeError: get buffer called on incompatible receiver");
        return .{};
    }

    if this.object.elements.count > 0 return this.object.elements[0];

    if this.object.viewed_array_buffer return .{ type = .OBJECT, object = this.object.viewed_array_buffer };

    return .{ type = .UNDEFINED };
}

data_view_byte_length_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .DATA_VIEW {
        throw_exception(vm, "TypeError: get byteLength called on incompatible receiver");
        return .{};
    }

    buffer_object := this.object.viewed_array_buffer;
    if !buffer_object && this.object.elements.count > 0 && this.object.elements[0].type == .OBJECT {
        buffer_object = this.object.elements[0].object;
    }

    if buffer_object && buffer_object.is_detached return .{ type = .NUMBER, number = 0 };

    if this.object.elements.count >= 3 {
        byte_offset := 0;

        if this.object.elements.count >= 2 && this.object.elements[1].type == .NUMBER {
            byte_offset = cast(int) this.object.elements[1].number;
        }

        buffer_length := ifx buffer_object then buffer_object.primitive_value.s.count else 0;

        if this.object.elements[2].type == .UNDEFINED {
            if byte_offset > buffer_length return .{ type = .NUMBER, number = 0 };

            return .{ type = .NUMBER, number = cast(float64) (buffer_length - byte_offset) };
        } else if this.object.elements[2].type == .NUMBER {
            byte_length := cast(int) this.object.elements[2].number;

            if byte_offset + byte_length > buffer_length return .{ type = .NUMBER, number = 0 };

            return .{ type = .NUMBER, number = cast(float64) byte_length };
        }
    }

    return .{ type = .NUMBER, number = 0 };
}

data_view_byte_offset_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .DATA_VIEW {
        throw_exception(vm, "TypeError: get byteOffset called on incompatible receiver");
        return .{};
    }

    buffer_object := this.object.viewed_array_buffer;
    if !buffer_object && this.object.elements.count > 0 && this.object.elements[0].type == .OBJECT {
        buffer_object = this.object.elements[0].object;
    }

    if buffer_object && buffer_object.is_detached return .{ type = .NUMBER, number = 0 };

    if this.object.elements.count >= 2 && this.object.elements[1].type == .NUMBER {
        byte_offset   := cast(int) this.object.elements[1].number;
        buffer_length := ifx buffer_object then buffer_object.primitive_value.s.count else 0;

        if this.object.elements.count >= 3 && this.object.elements[2].type == .NUMBER {
            byte_length := cast(int) this.object.elements[2].number;

            if byte_offset + byte_length > buffer_length return .{ type = .NUMBER, number = 0 };
        } else {
            if byte_offset > buffer_length return .{ type = .NUMBER, number = 0 };
        }

        return .{ type = .NUMBER, number = cast(float64) byte_offset };
    }

    return .{ type = .NUMBER, number = 0 };
}

data_view_get_uint8 :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT || this.object.kind != .DATA_VIEW {
        throw_exception(vm, "TypeError: Method DataView.prototype.getUint8 called on incompatible receiver");
        return .{};
    }

    if this.object.elements.count < 3 return .{ type = .UNDEFINED };

    buffer_value := this.object.elements[0];

    if buffer_value.type != .OBJECT || (buffer_value.object.kind != .ARRAY_BUFFER && buffer_value.object.kind != .SHARED_ARRAY_BUFFER) return .{ type = .UNDEFINED };

    buffer_object := buffer_value.object;
    if buffer_object.is_detached {
        throw_exception(vm, "TypeError: ArrayBuffer is detached");
        return .{};
    }

    byte_offset   := cast(int) this.object.elements[1].number;
    buffer_length := buffer_object.primitive_value.s.count;

    byte_length := 0;
    if this.object.elements[2].type == .UNDEFINED {
        if byte_offset > buffer_length {
            throw_exception(vm, "RangeError: Offset out of bounds");
            return .{};
        }

        byte_length = buffer_length - byte_offset;
    } else {
        byte_length = cast(int) this.object.elements[2].number;

        if byte_offset + byte_length > buffer_length {
            throw_exception(vm, "RangeError: View out of bounds");
            return .{};
        }
    }

    index := 0;

    if arguments.count > 0 {
        index_number := value_to_number(arguments[0]);
        if isnan(index_number) || isinf(index_number) || index_number < 0 {
            throw_exception(vm, "RangeError: Invalid index");
            return .{};
        }

        index = cast(int) index_number;
    }

    if index >= byte_length {
        throw_exception(vm, "RangeError: Index out of bounds");
        return .{};
    }

    data_pointer := buffer_object.primitive_value.s.data;
    if !data_pointer return .{ type = .NUMBER, number = 0 };

    value := data_pointer[byte_offset + index];

    return .{ type = .NUMBER, number = cast(float64) value };
}
