init_vm_typed_arrays :: (vm: *Vm) {
    init_typed_array(vm, "Uint8Array",        .UINT8_ARRAY,         *vm.uint8_array_prototype,         typed_array_constructor_uint8);
    init_typed_array(vm, "Int8Array",         .INT8_ARRAY,          *vm.int8_array_prototype,          typed_array_constructor_int8);
    init_typed_array(vm, "Uint8ClampedArray", .UINT8_CLAMPED_ARRAY, *vm.uint8_clamped_array_prototype, typed_array_constructor_uint8_clamped);
    init_typed_array(vm, "Uint16Array",       .UINT16_ARRAY,        *vm.uint16_array_prototype,        typed_array_constructor_uint16);
    init_typed_array(vm, "Int16Array",        .INT16_ARRAY,         *vm.int16_array_prototype,         typed_array_constructor_int16);
    init_typed_array(vm, "Uint32Array",       .UINT32_ARRAY,        *vm.uint32_array_prototype,        typed_array_constructor_uint32);
    init_typed_array(vm, "Int32Array",        .INT32_ARRAY,         *vm.int32_array_prototype,         typed_array_constructor_int32);
    init_typed_array(vm, "Float32Array",      .FLOAT32_ARRAY,       *vm.float32_array_prototype,       typed_array_constructor_float32);
    init_typed_array(vm, "Float64Array",      .FLOAT64_ARRAY,       *vm.float64_array_prototype,       typed_array_constructor_float64);
    init_typed_array(vm, "BigInt64Array",     .BIGINT64_ARRAY,      *vm.bigint64_array_prototype,      typed_array_constructor_bigint64);
    init_typed_array(vm, "BigUint64Array",    .BIGUINT64_ARRAY,     *vm.biguint64_array_prototype,     typed_array_constructor_biguint64);
}

init_typed_array :: (vm: *Vm, name: string, kind: Gc_Object_Kind, prototype_pointer: **Gc_Object, constructor: Native_Function) {
    object, prototype := add_global_object(vm, name, constructor, prototype_pointer, length = 3.0);
    if !object return;

    add_instance_method(vm, prototype, "set",      typed_array_set);
    add_instance_method(vm, prototype, "subarray", typed_array_subarray);
    add_instance_method(vm, prototype, "slice",    typed_array_slice);
    add_instance_method(vm, prototype, "fill",     typed_array_fill);
    add_instance_method(vm, prototype, "join",     typed_array_join);
    add_instance_method(vm, prototype, "indexOf",  typed_array_index_of);
    add_instance_method(vm, prototype, "includes", typed_array_includes);
    add_instance_method(vm, prototype, "reverse",  typed_array_reverse);
    add_instance_method(vm, prototype, "map",      typed_array_map);
    add_instance_method(vm, prototype, "filter",   typed_array_filter);
    add_instance_method(vm, prototype, "reduce",   typed_array_reduce);
    add_instance_method(vm, prototype, "forEach",  typed_array_for_each);

    bytes_per_element := 1;
    if kind == {
        case .UINT16_ARRAY; bytes_per_element = 2;
        case .INT16_ARRAY;  bytes_per_element = 2;
        case .UINT32_ARRAY; bytes_per_element = 4;
        case .INT32_ARRAY;  bytes_per_element = 4;
        case .FLOAT32_ARRAY; bytes_per_element = 4;
        case .FLOAT64_ARRAY; bytes_per_element = 8;
        case .BIGINT64_ARRAY; bytes_per_element = 8;
        case .BIGUINT64_ARRAY; bytes_per_element = 8;
    }

    bytes_per_element_value := Value.{ type = .NUMBER, number = cast(float64) bytes_per_element };
    add_static_property(vm, object, "BYTES_PER_ELEMENT", bytes_per_element_value);
    add_static_property(vm, prototype, "BYTES_PER_ELEMENT", bytes_per_element_value);
}

typed_array_constructor_uint8         :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .UINT8_ARRAY, 1); }
typed_array_constructor_int8          :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .INT8_ARRAY, 1); }
typed_array_constructor_uint8_clamped :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .UINT8_CLAMPED_ARRAY, 1); }
typed_array_constructor_uint16        :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .UINT16_ARRAY, 2); }
typed_array_constructor_int16         :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .INT16_ARRAY, 2); }
typed_array_constructor_uint32        :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .UINT32_ARRAY, 4); }
typed_array_constructor_int32         :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .INT32_ARRAY, 4); }
typed_array_constructor_float32       :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .FLOAT32_ARRAY, 4); }
typed_array_constructor_float64       :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .FLOAT64_ARRAY, 8); }
typed_array_constructor_bigint64      :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .BIGINT64_ARRAY, 8); }
typed_array_constructor_biguint64     :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return typed_array_constructor_impl(vm, this, arguments, is_new, .BIGUINT64_ARRAY, 8); }

typed_array_constructor_impl :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool, kind: Gc_Object_Kind, element_size: int) -> Value {
    if !is_new return .{};

    object := allocate_object(vm);
    object.kind = kind;

    if kind == {
        case .UINT8_ARRAY;         object.prototype = vm.uint8_array_prototype;
        case .INT8_ARRAY;          object.prototype = vm.int8_array_prototype;
        case .UINT8_CLAMPED_ARRAY; object.prototype = vm.uint8_clamped_array_prototype;
        case .UINT16_ARRAY;        object.prototype = vm.uint16_array_prototype;
        case .INT16_ARRAY;         object.prototype = vm.int16_array_prototype;
        case .UINT32_ARRAY;        object.prototype = vm.uint32_array_prototype;
        case .INT32_ARRAY;         object.prototype = vm.int32_array_prototype;
        case .FLOAT32_ARRAY;       object.prototype = vm.float32_array_prototype;
        case .FLOAT64_ARRAY;       object.prototype = vm.float64_array_prototype;
        case .BIGINT64_ARRAY;      object.prototype = vm.bigint64_array_prototype;
        case .BIGUINT64_ARRAY;     object.prototype = vm.biguint64_array_prototype;
    }

    length := 0;

    if arguments.count > 0 {
        arg := arguments[0];
        if arg.type == .NUMBER {
            length_f := arg.number;
            if isnan(length_f) {
                length = 0;
            } else if length_f < 0 || length_f > 104857600 {
                throw_exception(vm, "RangeError: Invalid typed array length");
                return .{};
            } else {
                length = cast(int) length_f;
            }
            buffer := cast(*u8) alloc(length * element_size);
            memset(buffer, 0, length * element_size);
            object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };
        } else if arg.type == .OBJECT && arg.object != null && (arg.object.kind == .ARRAY_BUFFER || arg.object.kind == .SHARED_ARRAY_BUFFER) {
            ab := arg.object;
            byte_offset := 0;
            if arguments.count > 1 && arguments[1].type == .NUMBER {
                byte_offset = cast(int) arguments[1].number;
                if byte_offset < 0 byte_offset = 0;
            }
            has_explicit_length := false;
            explicit_length := 0;
            if arguments.count > 2 && arguments[2].type != .UNDEFINED {
                has_explicit_length = true;
                explicit_length = cast(int) value_to_number(arguments[2]);
                if explicit_length < 0 explicit_length = 0;
            }
            object.viewed_array_buffer = ab;
            object.viewed_byte_offset = byte_offset;
            if has_explicit_length {
                object.viewed_fixed_length = explicit_length;
            } else {
                object.viewed_fixed_length = -1;
            }
            object.primitive_value = .{ type = .STRING, s = string.{ 0, null } };
        } else if arg.type == .ARRAY || (arg.type == .OBJECT && (arg.object.kind == .ARRAY || is_typed_array(arg.object.kind))) {
            if is_typed_array(arg.object.kind) {
                length = get_typed_array_length(arg.object);
                buffer := cast(*u8) alloc(length * element_size);
                object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };
                for i: 0..length-1 {
                    set_typed_array_element(object, i, get_typed_array_element(arg.object, i));
                }
            } else {
                length = arg.object.elements.count;
                buffer := cast(*u8) alloc(length * element_size);
                object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };
                if kind == .BIGINT64_ARRAY {
                    for i: 0..length-1 {
                        elem := arg.object.elements[i];
                        (cast(*s64) buffer)[i] = ifx elem.type == .BIGINT then elem.bigint_val else cast(s64) value_to_number(elem);
                    }
                } else if kind == .BIGUINT64_ARRAY {
                    for i: 0..length-1 {
                        elem := arg.object.elements[i];
                        (cast(*u64) buffer)[i] = ifx elem.type == .BIGINT then cast,no_check(u64) elem.bigint_val else cast,no_check(u64) cast,no_check(s64) value_to_number(elem);
                    }
                } else {
                    for i: 0..length-1 {
                        set_typed_array_element(object, i, value_to_number(arg.object.elements[i]));
                    }
                }
            }
        } else {
            object.primitive_value = .{ type = .STRING, s = string.{ 0, null } };
        }
    } else {
        object.primitive_value = .{ type = .STRING, s = string.{ 0, null } };
    }

    return .{ type = .OBJECT, object = object };
}

typed_array_set :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 {
        source := arguments[0];
        offset := 0;

        if arguments.count > 1 && arguments[1].type == .NUMBER {
            offset_f := arguments[1].number;
            if isnan(offset_f) {
                offset = 0;
            } else if offset_f < 0 || offset_f > 104857600 {
                throw_exception(vm, "RangeError: Invalid typed array offset");
                return .{};
            } else {
                offset = cast(int) offset_f;
            }
        }

        if offset < 0 return .{};

        dst_len := get_typed_array_length(this.object);

        if source.type == .ARRAY || (source.type == .OBJECT && (source.object.kind == .ARRAY || is_typed_array(source.object.kind))) {
            if is_typed_array(source.object.kind) {
                copy_len := get_typed_array_length(source.object);
                if offset + copy_len > dst_len copy_len = dst_len - offset;
                for i: 0..copy_len-1 {
                    set_typed_array_element(this.object, offset + i, get_typed_array_element(source.object, i));
                }
            } else {
                copy_len := source.object.elements.count;
                if offset + copy_len > dst_len copy_len = dst_len - offset;
                for i: 0..copy_len-1 {
                    set_typed_array_element(this.object, offset + i, value_to_number(source.object.elements[i]));
                }
            }
        }
    }
    return .{ type = .UNDEFINED };
}

typed_array_subarray :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object {
        src_obj := this.object;

        total_length := get_typed_array_length(src_obj);
        start := 0;
        end   := total_length;

        if arguments.count > 0 {
            begin_arg := arguments[0];
            begin_num: float64;

            if begin_arg.type == .NUMBER {
                begin_num = begin_arg.number;
            } else if begin_arg.type == .UNDEFINED {
                begin_num = 0;
            } else {
                begin_num = abstract_to_number(vm, begin_arg);
                if vm.has_exception return .{};

                if is_detached_buffer(src_obj) {
                    throw_exception(vm, "TypeError: ArrayBuffer was detached during argument evaluation");
                    return .{};
                }
            }

            if !isnan(begin_num) {
                start = cast(int) begin_num;
                if start < 0 start = max(0, total_length + start);
                if start > total_length start = total_length;
            }
        }

        if arguments.count > 1 {
            end_arg := arguments[1];
            end_num: float64;

            if end_arg.type == .NUMBER {
                end_num = end_arg.number;
            } else if end_arg.type == .UNDEFINED {
                end_num = cast(float64) total_length;
            } else {
                end_num = abstract_to_number(vm, end_arg);
                if vm.has_exception return .{};

                if is_detached_buffer(src_obj) {
                    throw_exception(vm, "TypeError: ArrayBuffer was detached during argument evaluation");
                    return .{};
                }
            }

            if !isnan(end_num) {
                end = cast(int) end_num;
                if end < 0 end = max(0, total_length + end);
                if end > total_length end = total_length;
            } else {
                end = 0;
            }
        }

        if start > end start = end;

        length := end - start;

        byte_count := src_obj.primitive_value.s.count;
        element_size := 1;
        if total_length > 0 element_size = byte_count / total_length;

        object := allocate_object(vm);
        object.kind = src_obj.kind;
        object.prototype = src_obj.prototype;

        buffer := cast(*u8) alloc(length * element_size);
        if length > 0 && src_obj.primitive_value.s.data != null {
            memcpy(buffer, src_obj.primitive_value.s.data + start * element_size, length * element_size);
        }

        object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };

        return .{ type = .OBJECT, object = object };
    }

    return .{ type = .UNDEFINED };
}

typed_array_slice :: typed_array_subarray;

typed_array_fill :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 {
        value := value_to_number(arguments[0]);

        start := 0;
        end := get_typed_array_length(this.object);

        if arguments.count > 1 && arguments[1].type == .NUMBER {
            start = cast(int) arguments[1].number;
            if start < 0 start = max(0, end + start);
            if start > end start = end;
        }

        if arguments.count > 2 && arguments[2].type == .NUMBER {
            end = cast(int) arguments[2].number;
            if end < 0 end = max(0, get_typed_array_length(this.object) + end);
            if end > get_typed_array_length(this.object) end = get_typed_array_length(this.object);
        }

        if start > end start = end;
        length := end - start;

        for i: start..end-1 {
            set_typed_array_element(this.object, i, value);
        }

        return this;
    }
    return .{ type = .UNDEFINED };
}

typed_array_join :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object {
        separator := ",";
        if arguments.count > 0 && arguments[0].type == .STRING separator = arguments[0].s;

        builder: String_Builder;
        builder.allocator = temp;

        len := get_typed_array_length(this.object);
        for i: 0..len-1 {
            if i > 0 append(*builder, separator);
            append(*builder, tprint("%", get_typed_array_element(this.object, i)));
        }

        return .{ type = .STRING, s = builder_to_string(*builder,, allocator = temp) };
    }
    return .{ type = .UNDEFINED };
}

typed_array_index_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 {
        search_element := value_to_number(arguments[0]);
        len := get_typed_array_length(this.object);

        start := 0;
        if arguments.count > 1 && arguments[1].type == .NUMBER {
            start = cast(int) arguments[1].number;
            if start < 0 start = max(0, len + start);
            if start > len start = len;
        }

        for i: start..len-1 {
            if get_typed_array_element(this.object, i) == search_element return .{ type = .NUMBER, number = cast(float64) i };
        }
    }
    return .{ type = .NUMBER, number = -1.0 };
}

typed_array_includes :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    index_val := typed_array_index_of(vm, this, arguments, is_new);
    if index_val.number >= 0 return .{ type = .BOOLEAN, boolean = true };
    return .{ type = .BOOLEAN, boolean = false };
}

typed_array_reverse :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object {
        len := get_typed_array_length(this.object);
        for i: 0..(len / 2)-1 {
            temp := get_typed_array_element(this.object, i);
            set_typed_array_element(this.object, i, get_typed_array_element(this.object, len - 1 - i));
            set_typed_array_element(this.object, len - 1 - i, temp);
        }
        return this;
    }
    return .{ type = .UNDEFINED };
}

typed_array_map :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 && arguments[0].type == .FUNCTION {
        length := get_typed_array_length(this.object);
        element_size := this.object.primitive_value.s.count / max(1, length);

        object := allocate_object(vm);
        object.kind = this.object.kind;
        object.prototype = this.object.prototype;
        buffer := cast(*u8) alloc(length * element_size);
        object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };

        func := arguments[0];
        args: [3] Value;
        args[2] = this;

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        for i: 0..length-1 {
            args[0] = .{ type = .NUMBER, number = get_typed_array_element(this.object, i) };
            args[1] = .{ type = .NUMBER, number = cast(float64) i };
            result := call_value(vm, this_argument, func, args);
            set_typed_array_element(object, i, value_to_number(result));
        }

        return .{ type = .OBJECT, object = object };
    }
    return .{ type = .UNDEFINED };
}

typed_array_filter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 && arguments[0].type == .FUNCTION {
        length := get_typed_array_length(this.object);
        element_size := this.object.primitive_value.s.count / max(1, length);

        func := arguments[0];
        args: [3] Value;
        args[2] = this;

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        temp_buffer := cast(*u8) alloc(length * element_size);
        defer free(temp_buffer);

        temp_obj: Gc_Object;
        temp_obj.kind = this.object.kind;
        temp_obj.primitive_value = .{ type = .STRING, s = string.{ length * element_size, temp_buffer } };

        filtered_length := 0;

        for i: 0..length-1 {
            args[0] = .{ type = .NUMBER, number = get_typed_array_element(this.object, i) };
            args[1] = .{ type = .NUMBER, number = cast(float64) i };

            result := call_value(vm, this_argument, func, args);
            if is_truthy(result) {
                set_typed_array_element(*temp_obj, filtered_length, get_typed_array_element(this.object, i));
                filtered_length += 1;
            }
        }

        object := allocate_object(vm);
        object.kind = this.object.kind;
        object.prototype = this.object.prototype;
        buffer := cast(*u8) alloc(filtered_length * element_size);
        if filtered_length > 0 memcpy(buffer, temp_buffer, filtered_length * element_size);
        object.primitive_value = .{ type = .STRING, s = string.{ filtered_length * element_size, buffer } };

        return .{ type = .OBJECT, object = object };
    }
    return .{ type = .UNDEFINED };
}

typed_array_reduce :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 && arguments[0].type == .FUNCTION {
        length := get_typed_array_length(this.object);
        if length == 0 && arguments.count == 1 {
            throw_exception(vm, "Reduce of empty array with no initial value");
            return .{};
        }

        func := arguments[0];
        args: [4] Value;

        start_index := 0;
        accumulator: Value;

        if arguments.count > 1 {
            accumulator = arguments[1];
        } else {
            accumulator = .{ type = .NUMBER, number = get_typed_array_element(this.object, 0) };
            start_index = 1;
        }

        for i: start_index..length-1 {
            args[0] = accumulator;
            args[1] = .{ type = .NUMBER, number = get_typed_array_element(this.object, i) };
            args[2] = .{ type = .NUMBER, number = cast(float64) i };
            args[3] = this;
            accumulator = call_value(vm, .{ type = .UNDEFINED }, func, args);
        }

        return accumulator;
    }
    return .{ type = .UNDEFINED };
}

typed_array_for_each :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && is_typed_array(this.object.kind) && this.object && arguments.count > 0 && arguments[0].type == .FUNCTION {
        length := get_typed_array_length(this.object);

        func := arguments[0];
        args: [3] Value;
        args[2] = this;

        this_argument := ifx arguments.count > 1 then arguments[1] else Value.{};

        for i: 0..length-1 {
            args[0] = .{ type = .NUMBER, number = get_typed_array_element(this.object, i) };
            args[1] = .{ type = .NUMBER, number = cast(float64) i };
            call_value(vm, this_argument, func, args);
        }
    }
    return .{ type = .UNDEFINED };
}

is_detached_buffer :: (object: *Gc_Object) -> bool {
    if !object return true;

    target := object;
    if is_typed_array(object.kind) {
        if object.viewed_array_buffer {
            target = object.viewed_array_buffer;
        }
    }

    return target.is_detached;
}