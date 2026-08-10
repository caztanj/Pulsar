get_property_or_undefined :: inline (vm: *Vm, object: *Gc_Object, name: string, imm: int = -1) -> Value {
    found, result := lookup_property(vm, object, name, imm);
    if found return result;
    return .{ type = .UNDEFINED };
}

add_inline_cache :: inline (cache: *Inline_Cache, incoming_shape: *Shape, offset: s32, target_shape: *Shape = null) {
    count := cast(int)cache.count;
    if count >= PIC_SIZE return;

    for i: 0..count - 1 if cache.shapes[i] == incoming_shape return;

    cache.shapes[count]  = incoming_shape;
    cache.offsets[count] = offset;
    if target_shape cache.target_shapes[count] = target_shape;

    cache.count += 1;
}

lookup_property :: (vm: *Vm, object: *Gc_Object, name: string, imm: int = -1) -> found: bool, Value {
    is_all_digits := name.count > 0 && name[0] >= "0" && name[0] <= "9";

    if is_all_digits {
        for cast([] u8) name {
            if it < "0" || it > "9" {
                is_all_digits = false;
                break;
            }
        }
    }

    parsed_index := -1;

    if is_all_digits {
        name_copy       := name;
        parsed, success := parse_int(*name_copy);

        if success && parsed >= 0 && parsed < 1048576 parsed_index = parsed;
        else                                          is_all_digits = false;
    }

    current := object;
    while current {
        if is_all_digits {
            if is_typed_array(current.kind) {
                len := get_typed_array_length(current);
                if parsed_index < len {
                    return true, .{ type = .NUMBER, number = get_typed_array_element(current, parsed_index) };
                }
            } else if parsed_index < current.elements.count {
                if current.elements[parsed_index].type != .EMPTY return true, current.elements[parsed_index];
            }
        } else {
            if name == "length" {
                if current.kind == .ARRAY {
                    len := cast(float64) current.elements.count;
                    if cast(float64) current.array_length > len {
                        len = cast(float64) current.array_length;
                    }
                    return true, .{ type = .NUMBER, number = len };
                }
                if is_typed_array(current.kind) return true, .{ type = .NUMBER, number = cast(float64) get_typed_array_length(current) };
            }
            if name == "size" {
                if current.kind == .SET return true, .{ type = .NUMBER, number = cast(float64) current.map_entries.count };
                if current.kind == .MAP return true, .{ type = .NUMBER, number = cast(float64) (current.map_entries.count / 2) };
            }

            if !ends_with(name, "__getter__") && !ends_with(name, "__setter__") {
                getter_name := tprint("%__getter__", name);
                if current.shape {
                    offset, found := shape_lookup_property(current.shape, getter_name, -1);
                    if found && offset < current.fields.count && current.fields[offset].type != .UNDEFINED {
                        getter_val := current.fields[offset];
                        if getter_val.type == .FUNCTION || getter_val.type == .NATIVE_FUNCTION {
                            this_val := Value.{ type = .OBJECT, object = object };
                            return true, call_value(vm, this_val, getter_val, .[]);
                        }
                    }
                }
            }

            if current.kind == .GLOBAL_PROXY {
                found_global, global_idx := get_global_index(vm, name);
                target_realm := ifx current.realm then current.realm else vm.current_realm;
                if found_global && target_realm.globals[global_idx].type != .EMPTY return true, target_realm.globals[global_idx];
            }

            if name == "constructor" {
                target_realm := ifx object.realm then object.realm else (ifx current.realm then current.realm else vm.current_realm);
                if current == vm.object_prototype {
                    found, idx := get_global_index(vm, "Object");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.number_prototype {
                    found, idx := get_global_index(vm, "Number");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.boolean_prototype {
                    found, idx := get_global_index(vm, "Boolean");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.string_prototype {
                    found, idx := get_global_index(vm, "String");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.array_prototype {
                    found, idx := get_global_index(vm, "Array");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.function_prototype {
                    found, idx := get_global_index(vm, "Function");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.symbol_prototype {
                    found, idx := get_global_index(vm, "Symbol");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.bigint_prototype {
                    found, idx := get_global_index(vm, "BigInt");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.regexp_prototype {
                    found, idx := get_global_index(vm, "RegExp");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.date_prototype {
                    found, idx := get_global_index(vm, "Date");
                    if found return true, target_realm.globals[idx];
                } else if current == vm.array_buffer_prototype {
                    found, idx := get_global_index(vm, "ArrayBuffer");
                    if found return true, target_realm.globals[idx];
                }
            }

            if current.shape {
                offset, found := shape_lookup_property(current.shape, name, imm);
                if found && offset < current.fields.count && current.fields[offset].type != .EMPTY return true, current.fields[offset];
            }
        }

        if current.kind == .PROXY {
            offset_h, found_h := shape_lookup_property(current.shape, "handler", -1);
            offset_t, found_t := shape_lookup_property(current.shape, "target", -1);
            if found_h && found_t && offset_h < current.fields.count && offset_t < current.fields.count {
                handler := current.fields[offset_h];
                target  := current.fields[offset_t];

                if handler.type == .OBJECT {
                    found_get, get_val := lookup_property(vm, handler.object, "get");
                    if found_get && (get_val.type == .FUNCTION || get_val.type == .NATIVE_FUNCTION) {
                        target_arg   := target;
                        prop_arg     := Value.{ type = .STRING, s = name };
                        receiver_arg := Value.{ type = .OBJECT, object = object };
                        res := call_value(vm, handler, get_val, .[target_arg, prop_arg, receiver_arg]);
                        return true, res;
                    }
                }

                if target.type == .OBJECT {
                    f, v := lookup_property(vm, target.object, name);
                    return f, v;
                }
            }
        }

        current = current.prototype;
    }

    return false, .{};
}

has_property :: (vm: *Vm, object: *Gc_Object, name: string) -> bool {
    if !object return false;

    if object.kind == .PROXY {
        offset_h, found_h := shape_lookup_property(object.shape, "handler", -1);
        offset_t, found_t := shape_lookup_property(object.shape, "target", -1);
        if found_h && found_t && offset_h < object.fields.count && offset_t < object.fields.count {
            handler := object.fields[offset_h];
            target  := object.fields[offset_t];

            if handler.type == .OBJECT || handler.type == .ARRAY || handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
                found_trap, trap_val := lookup_property(vm, handler.object, "has");
                if vm.has_exception return false;

                if found_trap && (trap_val.type == .FUNCTION || trap_val.type == .NATIVE_FUNCTION) {
                    target_arg   := target;
                    prop_arg     := Value.{ type = .STRING, s = name };
                    res := call_value(vm, handler, trap_val, .[target_arg, prop_arg]);
                    if vm.has_exception return false;
                    return is_truthy(res);
                } else if found_trap && trap_val.type != .UNDEFINED && trap_val.type != .NULL {
                    throw_exception(vm, "TypeError: Proxy has trap is not callable");
                    return false;
                }
            }

            if target.type == .OBJECT || target.type == .ARRAY || target.type == .FUNCTION || target.type == .NATIVE_FUNCTION {
                return has_property(vm, target.object, name);
            }
        }
    }

    if object.kind == .GLOBAL_PROXY {
        found_global, global_idx := get_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if found_global && target_realm.globals[global_idx].type != .EMPTY return true;
    }

    is_all_digits := name.count > 0 && name[0] >= "0" && name[0] <= "9";
    if is_all_digits {
        for cast([] u8) name {
            if it < "0" || it > "9" {
                is_all_digits = false;
                break;
            }
        }
    }

    parsed_index := -1;
    if is_all_digits {
        name_copy       := name;
        parsed, success := parse_int(*name_copy);
        if success && parsed >= 0 && parsed < 1048576 parsed_index = parsed;
        else                                          is_all_digits = false;
    }

    current := object;
    while current {
        if is_all_digits {
            if is_typed_array(current.kind) {
                len := get_typed_array_length(current);
                if parsed_index < len return true;
            } else if parsed_index < current.elements.count {
                if current.elements[parsed_index].type != .EMPTY return true;
            }
        } else {
            if name == "length" {
                if current.kind == .ARRAY return true;
                if is_typed_array(current.kind) return true;
            }
            if name == "size" {
                if current.kind == .SET || current.kind == .MAP return true;
            }

            if current.shape {
                getter_name := tprint("%__getter__", name);
                offset_g, found_g := shape_lookup_property(current.shape, getter_name, -1);
                if found_g && offset_g < current.fields.count && current.fields[offset_g].type != .UNDEFINED return true;

                setter_name := tprint("%__setter__", name);
                offset_s, found_s := shape_lookup_property(current.shape, setter_name, -1);
                if found_s && offset_s < current.fields.count && current.fields[offset_s].type != .UNDEFINED return true;

                offset, found := shape_lookup_property(current.shape, name, -1);
                if found && offset < current.fields.count && current.fields[offset].type != .EMPTY return true;
            }
        }

        current = current.prototype;
    }

    return false;
}

set_object_property :: (vm: *Vm, object: *Gc_Object, name: string, value: Value, imm: int = -1) {
    is_all_digits := name.count > 0 && name[0] >= "0" && name[0] <= "9";

    if is_all_digits {
        for cast([] u8) name {
            if it < "0" || it > "9" {
                is_all_digits = false;
                break;
            }
        }
    }

    if is_all_digits {
        name_copy       := name;
        parsed, success := parse_int(*name_copy);

        if success {
            if object.kind == .ARRAY {
                if parsed >= cast(int) object.array_length && parsed < 4294967295 {
                    object.array_length = cast(u32) (parsed + 1);
                }
            }

            if is_typed_array(object.kind) {
                len := get_typed_array_length(object);
                if parsed >= 0 && parsed < len {
                    set_typed_array_element(object, parsed, value_to_number(value));
                    return;
                }
            }

            if parsed >= 0 && parsed < 1048576 {
                while object.elements.count <= parsed array_add(*object.elements, .{});

                object.elements[parsed] = value;

                write_barrier(vm, object, value);

                return;
            }
        }
    }

    if object.kind == .GLOBAL_PROXY {
        index := get_or_add_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        target_realm.globals[index] = value;
        return;
    }

    if name == "length" && object.kind == .ARRAY {
        len_val := value_to_number(value);
        len := cast(int) len_val;
        if len >= 0 && len <= 4294967295 && cast(float64) len == len_val {
            old_len_f := cast(float64) object.elements.count;
            if cast(float64) object.array_length > old_len_f {
                old_len_f = cast(float64) object.array_length;
            }
            old_len := cast(int) old_len_f;

            if len < old_len {
                object.array_length = cast(u32) len;
                if len < object.elements.count {
                    object.elements.count = len;
                }
            } else if len > old_len {
                object.array_length = cast(u32) len;
            }
            return;
        } else {
            throw_exception(vm, "RangeError: Invalid array length");
            return;
        }
    }

    if name == "@@Symbol.toStringTag" || ((object == vm.async_generator_prototype || object == vm.generator_prototype) && name == "constructor") {
        if object.shape {
            offset, found := shape_lookup_property(object.shape, name, -1);
            if found return;
        }
    }

    if name == "length" || name == "name" {
        current := object;
        is_func := false;
        while current {
            if current == vm.function_prototype {
                is_func = true;
                break;
            }
            current = current.prototype;
        }
        if is_func {
            if object.shape {
                offset, found := shape_lookup_property(object.shape, name, -1);
                if found return;
            }
        }
    }

    if name == "prototype" {
        is_native_func := false;
        if object.realm {
            for g: object.realm.globals {
                if g.type == .NATIVE_FUNCTION && g.object == object {
                    is_native_func = true;
                    break;
                }
            }
        }
        if !is_native_func && vm.async_function_constructor_object && object == vm.async_function_constructor_object {
            is_native_func = true;
        }
        if is_native_func {
            if object.shape {
                offset, found := shape_lookup_property(object.shape, name, -1);
                if found return;
            }
        }
    }

    if !ends_with(name, "__getter__") && !ends_with(name, "__setter__") {
        setter_name := tprint("%__setter__", name);
        current := object;
        while current {
            if current.shape {
                offset, found := shape_lookup_property(current.shape, setter_name, -1);
                if found && offset < current.fields.count && current.fields[offset].type != .UNDEFINED {
                    setter_val := current.fields[offset];
                    if setter_val.type == .FUNCTION || setter_val.type == .NATIVE_FUNCTION {
                        this_val := Value.{ type = .OBJECT, object = object };
                        call_args: [1] Value = .[ value ];
                        call_value(vm, this_val, setter_val, call_args);
                        return;
                    }
                }
            }
            current = current.prototype;
        }
    }

    if !object.shape object.shape = vm.root_shape;

    offset, found := shape_lookup_property(object.shape, name, imm);
    if !found {
        new_shape, new_offset := transition_shape(vm, object.shape, name);

        object.shape = new_shape;
        offset       = new_offset;
    }

    while object.fields.count <= offset array_add(*object.fields, .{});

    object.fields[offset] = value;

    write_barrier(vm, object, value);
}

add_instance_method :: (vm: *Vm, prototype: *Gc_Object, name: string, func: Native_Function) {
    value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = func,
    };

    set_object_property(vm, prototype, name, value);
}

add_static_method :: (vm: *Vm, object: *Gc_Object, name: string, func: Native_Function) {
    value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = func,
    };

    set_object_property(vm, object, name, value);
}

add_static_property :: (vm: *Vm, object: *Gc_Object, name: string, val: Value) {
    set_object_property(vm, object, name, val);
}

transition_shape :: (vm: *Vm, current_shape: *Shape, property_name: string) -> *Shape, int {
    next_shape_pointer := table_find_pointer(*current_shape.transitions, property_name);
    if next_shape_pointer return next_shape_pointer.*, current_shape.next_offset;

    if current_shape.property_names.count > 2048 {
        throw_exception(vm, "Pulsar Limit: Objects cannot have more than 2048 properties (Dictionary mode not implemented)");
        return current_shape, 0;
    }

    new_shape := New(Shape);

    array_add(*vm.shapes, new_shape);

    array_reserve(*new_shape.property_names, current_shape.property_names.count + 1);

    for current_shape.property_names {
        array_add(*new_shape.property_names, it);

        old_offset := table_find_pointer(*current_shape.property_offsets, it).*;

        table_add(*new_shape.property_offsets, it, old_offset);
    }

    offset := current_shape.next_offset;

    array_add(*new_shape.property_names, property_name);
    table_add(*new_shape.property_offsets, property_name, offset);

    new_shape.next_offset = offset + 1;

    table_add(*current_shape.transitions, property_name, new_shape);

    return new_shape, offset;
}

shape_lookup_property :: inline (shape: *Shape, property_name: string, imm: int = -1) -> int, bool {
    if imm >= 0 {
        if imm >= shape.fast_offsets.count {
            old_count := shape.fast_offsets.count;

            array_resize(*shape.fast_offsets, imm + 1);

            for i: old_count..shape.fast_offsets.count - 1 shape.fast_offsets[i] = -1;
        }

        offset := shape.fast_offsets[imm];

        if offset >= 0 return offset, true;
        if offset == -2 return -1, false;

        offset_pointer := table_find_pointer(*shape.property_offsets, property_name);

        if offset_pointer {
            shape.fast_offsets[imm] = offset_pointer.*;

            return offset_pointer.*, true;
        } else {
            shape.fast_offsets[imm] = -2;

            return -1, false;
        }
    }

    offset_pointer := table_find_pointer(*shape.property_offsets, property_name);

    if offset_pointer return offset_pointer.*, true;

    return -1, false;
}

get_symbol_string_key :: (symbol_val: *Value) -> string {
    desc := "";
    if symbol_val.symbol_object && symbol_val.symbol_object.primitive_value.type == .STRING {
        desc = symbol_val.symbol_object.primitive_value.s;
    }
    return tprint("@@%", desc);
}

is_constructor :: (vm: *Vm, val: Value) -> bool {
    if val.type == .FUNCTION {
        if !val.function.function return false;
        flags := val.function.function.flags;
        if (flags & .ASYNC) || (flags & .ARROW) || (flags & .GENERATOR) return false;
        return true;
    }
    if val.type == .NATIVE_FUNCTION {
        if val.object && val.object.is_not_constructor return false;
        return true;
    }
    if val.type == .OBJECT && val.object {
        if val.object.kind == .PROXY return true;
    }
    return false;
}


