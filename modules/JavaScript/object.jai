lookup_property :: (vm: *Vm, object: *Gc_Object, name: string, imm: int = -1, has_receiver: bool = false, receiver: Value = .{}) -> found: bool, Value {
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
        if current.shape && current.shape.has_accessors {
            if !ends_with(name, "__getter__") && !ends_with(name, "__setter__") {
                getter_name := tprint("%__getter__", name);
                offset, found := shape_lookup_property(current.shape, getter_name, -1);
                if found && offset < current.fields.count && current.fields[offset].type != .UNDEFINED {
                    getter_value := current.fields[offset];
                    if getter_value.type == .FUNCTION || getter_value.type == .NATIVE_FUNCTION {
                        this_value := ifx has_receiver then receiver else Value.{ type = .OBJECT, object = object };
                        return true, call_value(vm, this_value, getter_value, .[]);
                    }
                }
            }
        }

        if is_all_digits {
            if is_typed_array(current.kind) {
                length := get_typed_array_length(current);
                if parsed_index >= 0 && parsed_index < length {
                    return true, .{ type = .NUMBER, number = get_typed_array_element(current, parsed_index) };
                }
                return false, .{};
            } else if parsed_index < current.elements.count {
                if current.elements[parsed_index].type != .EMPTY return true, current.elements[parsed_index];
            }
        } else {
            if name == "length" {
                if current.kind == .ARRAY {
                    array_length_value := cast(float64) max(cast(u32) current.elements.count, current.array_length);
                    return true, .{ type = .NUMBER, number = array_length_value };
                }
                if is_typed_array(current.kind) return true, .{ type = .NUMBER, number = cast(float64) get_typed_array_length(current) };
            }
            if name == "size" {
                if current.kind == .SET return true, .{ type = .NUMBER, number = cast(float64) current.map_entries.count };
                if current.kind == .MAP return true, .{ type = .NUMBER, number = cast(float64) (current.map_entries.count / 2) };
            }

            if current.kind == .GLOBAL_PROXY && !is_internal_property_key(name) {
                found_global, global_index := get_global_index(vm, name);
                target_realm := ifx current.realm then current.realm else vm.current_realm;
                if found_global && target_realm.globals[global_index].type != .EMPTY return true, target_realm.globals[global_index];
            }

            if name == "constructor" {
                target_realm := ifx object.realm then object.realm else (ifx current.realm then current.realm else vm.current_realm);
                if current == vm.object_prototype {
                    found, index := get_global_index(vm, "Object");
                    if found return true, target_realm.globals[index];
                } else if current == vm.number_prototype {
                    found, index := get_global_index(vm, "Number");
                    if found return true, target_realm.globals[index];
                } else if current == vm.boolean_prototype {
                    found, index := get_global_index(vm, "Boolean");
                    if found return true, target_realm.globals[index];
                } else if current == vm.string_prototype {
                    found, index := get_global_index(vm, "String");
                    if found return true, target_realm.globals[index];
                } else if current == vm.array_prototype {
                    found, index := get_global_index(vm, "Array");
                    if found return true, target_realm.globals[index];
                } else if current == vm.function_prototype {
                    found, index := get_global_index(vm, "Function");
                    if found return true, target_realm.globals[index];
                } else if current == vm.symbol_prototype {
                    found, index := get_global_index(vm, "Symbol");
                    if found return true, target_realm.globals[index];
                } else if current == vm.bigint_prototype {
                    found, index := get_global_index(vm, "BigInt");
                    if found return true, target_realm.globals[index];
                } else if current == vm.regexp_prototype {
                    found, index := get_global_index(vm, "RegExp");
                    if found return true, target_realm.globals[index];
                } else if current == vm.date_prototype {
                    found, index := get_global_index(vm, "Date");
                    if found return true, target_realm.globals[index];
                } else if current == vm.array_buffer_prototype {
                    found, index := get_global_index(vm, "ArrayBuffer");
                    if found return true, target_realm.globals[index];
                }
            }
        }

        if current.shape {
            offset, found := shape_lookup_property(current.shape, name, imm);
            if found && offset < current.fields.count && current.fields[offset].type != .EMPTY return true, current.fields[offset];
        }

        if !starts_with(name, "attr_") && !starts_with(name, "__") && current.kind == .PROXY {
            offset_handler, found_handler := shape_lookup_property(current.shape, "handler", -1);
            offset_target, found_target := shape_lookup_property(current.shape, "target", -1);
            if found_handler && found_target && offset_handler < current.fields.count && offset_target < current.fields.count {
                handler := current.fields[offset_handler];
                target  := current.fields[offset_target];

                if handler.type == .NULL || handler.type == .UNDEFINED {
                    throw_exception(vm, "TypeError: Cannot perform 'get' on a proxy that has been revoked");
                    return false, .{};
                }

                if handler.type == .OBJECT || handler.type == .ARRAY || handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
                    found_get, get_value := lookup_property(vm, handler.object, "get");
                    if vm.has_exception return false, .{};
                    if found_get && (get_value.type == .FUNCTION || get_value.type == .NATIVE_FUNCTION) {
                        target_argument   := target;
                        property_argument := Value.{ type = .STRING, s = name };
                        receiver_argument := Value.{ type = .OBJECT, object = object };
                        result := call_value(vm, handler, get_value, .[target_argument, property_argument, receiver_argument]);
                        return true, result;
                    }
                }

                if target.type == .OBJECT || target.type == .ARRAY || target.type == .FUNCTION || target.type == .NATIVE_FUNCTION {
                    target_found, target_value := lookup_property(vm, target.object, name);
                    return target_found, target_value;
                }
            }
        }

        current = current.prototype;
    }

    return false, .{};
}

#scope_module

get_property_or_undefined :: inline (vm: *Vm, object: *Gc_Object, name: string, imm: int = -1, has_receiver: bool = false, receiver: Value = .{}) -> Value {
    found, result := lookup_property(vm, object, name, imm, has_receiver, receiver);
    if found return result;
    return .{ type = .UNDEFINED };
}

add_inline_cache :: inline (cache: *Inline_Cache, incoming_shape: *Shape, offset: s32, target_shape: *Shape = null) {
    count := cast(int)cache.count;
    if count >= PIC_SIZE return;

    for cache_index: 0..count - 1 if cache.shapes[cache_index] == incoming_shape return;

    cache.shapes[count]  = incoming_shape;
    cache.offsets[count] = offset;
    if target_shape cache.target_shapes[count] = target_shape;

    cache.count += 1;
}

has_property :: (vm: *Vm, object: *Gc_Object, name: string) -> bool {
    if !object return false;

    if object.kind == .PROXY {
        offset_handler, found_handler := shape_lookup_property(object.shape, "handler", -1);
        offset_target, found_target := shape_lookup_property(object.shape, "target", -1);
        if found_handler && found_target && offset_handler < object.fields.count && offset_target < object.fields.count {
            handler := object.fields[offset_handler];
            target  := object.fields[offset_target];

            if handler.type == .NULL || handler.type == .UNDEFINED {
                throw_exception(vm, "TypeError: Cannot perform 'has' on a proxy that has been revoked");
                return false;
            }

            if handler.type == .OBJECT || handler.type == .ARRAY || handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
                found_trap, trap_value := lookup_property(vm, handler.object, "has");
                if vm.has_exception return false;

                if found_trap && (trap_value.type == .FUNCTION || trap_value.type == .NATIVE_FUNCTION) {
                    target_argument   := target;
                    property_argument := Value.{ type = .STRING, s = name };
                    result := call_value(vm, handler, trap_value, .[target_argument, property_argument]);
                    if vm.has_exception return false;
                    return is_truthy(result);
                } else if found_trap && trap_value.type != .UNDEFINED && trap_value.type != .NULL {
                    throw_exception(vm, "TypeError: Proxy has trap is not callable");
                    return false;
                }
            }

            if target.type == .OBJECT || target.type == .ARRAY || target.type == .FUNCTION || target.type == .NATIVE_FUNCTION {
                return has_property(vm, target.object, name);
            }
        }
    }

    if object.kind == .GLOBAL_PROXY && !is_internal_property_key(name) {
        found_global, global_index := get_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if found_global && target_realm.globals[global_index].type != .EMPTY return true;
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
                length := get_typed_array_length(current);
                if parsed_index < length return true;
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
                if current.shape.has_accessors {
                    getter_name := tprint("%__getter__", name);
                    offset_getter, found_getter := shape_lookup_property(current.shape, getter_name, -1);
                    if found_getter && offset_getter < current.fields.count && current.fields[offset_getter].type != .UNDEFINED return true;

                    setter_name := tprint("%__setter__", name);
                    offset_setter, found_setter := shape_lookup_property(current.shape, setter_name, -1);
                    if found_setter && offset_setter < current.fields.count && current.fields[offset_setter].type != .UNDEFINED return true;
                }

                offset, found := shape_lookup_property(current.shape, name, -1);
                if found && offset < current.fields.count && current.fields[offset].type != .EMPTY return true;
            }
        }

        current = current.prototype;
    }

    return false;
}

is_internal_property_key :: inline (name: string) -> bool {
    return starts_with(name, "attr_") || ends_with(name, "__getter__") || ends_with(name, "__setter__");
}

make_attr_name :: inline (prefix: string, name: string) -> string {
    length := prefix.count + name.count;
    buffer := cast(*u8) talloc(length);
    memcpy(buffer, prefix.data, prefix.count);
    memcpy(buffer + prefix.count, name.data, name.count);
    return string.{ count = length, data = buffer };
}

set_own_property :: inline (vm: *Vm, object: *Gc_Object, name: string, value: Value, imm: int = -1) {
    set_object_property(vm, object, name, value, imm, is_own = true);
}

set_object_property :: (vm: *Vm, object: *Gc_Object, name: string, value: Value, imm: int = -1, is_own: bool = false) {
    if object.kind == .ARRAY && name == "length" {
        length_value := value_to_number(value);
        length := cast(s64) length_value;
        if length >= 0 && length <= 4294967295 && cast(float64) length == length_value {
            object.array_length = cast(u32) length;
            if length < object.elements.count {
                object.elements.count = cast(int) length;
            }
            return;
        } else {
            throw_exception(vm, "RangeError: Invalid array length");
            return;
        }
    }

    if !is_own && !ends_with(name, "__getter__") && !ends_with(name, "__setter__") {
        if object.shape {
            if object.shape.has_accessors {
                setter_name := tprint("%__setter__", name);
                offset_setter, found_setter := shape_lookup_property(object.shape, setter_name, -1);
                if found_setter && offset_setter < object.fields.count && object.fields[offset_setter].type != .UNDEFINED {
                    setter_value := object.fields[offset_setter];
                    if setter_value.type == .FUNCTION || setter_value.type == .NATIVE_FUNCTION {
                        this_value := Value.{ type = .OBJECT, object = object };
                        call_arguments: [1] Value = .[ value ];
                        call_value(vm, this_value, setter_value, call_arguments);
                        return;
                    }
                }
                getter_name := tprint("%__getter__", name);
                offset_getter, found_getter := shape_lookup_property(object.shape, getter_name, -1);
                if found_getter && offset_getter < object.fields.count && object.fields[offset_getter].type != .UNDEFINED {
                    return;
                }
            }

            offset_own_property, found_own_property := shape_lookup_property(object.shape, name, -1);
            if found_own_property && offset_own_property < object.fields.count && object.fields[offset_own_property].type != .EMPTY {
                if object.shape.has_attributes {
                    offset_writable, found_writable := shape_lookup_property(object.shape, make_attr_name("attr_writable_", name), -1);
                    if found_writable && offset_writable < object.fields.count && object.fields[offset_writable].type == .BOOLEAN && !object.fields[offset_writable].boolean {
                        return;
                    }
                }
                object.fields[offset_own_property] = value;
                write_barrier(vm, object, value);
                return;
            }
        }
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

    parsed_digit_index := -1;
    if is_all_digits {
        name_copy       := name;
        parsed, success := parse_int(*name_copy);
        if success parsed_digit_index = parsed;
    }

    // Check existing own element
    if parsed_digit_index >= 0 && parsed_digit_index < object.elements.count && object.elements[parsed_digit_index].type != .EMPTY {
        if !is_own && object.shape && object.shape.has_attributes {
            offset_writable, found_writable := shape_lookup_property(object.shape, make_attr_name("attr_writable_", name), -1);
            if found_writable && offset_writable < object.fields.count && object.fields[offset_writable].type == .BOOLEAN && !object.fields[offset_writable].boolean {
                return;
            }
        }

        object.elements[parsed_digit_index] = value;

        if object.mapped_registers_data && parsed_digit_index < object.mapped_parameter_count {
            object.mapped_registers_data[parsed_digit_index] = value;
        }

        write_barrier(vm, object, value);
        return;
    }

    if !is_own && !ends_with(name, "__getter__") && !ends_with(name, "__setter__") {
        setter_name := "";
        current := object.prototype;
        while current {
            if current.shape && current.shape.has_accessors {
                if !setter_name setter_name = tprint("%__setter__", name);
                offset, found := shape_lookup_property(current.shape, setter_name, -1);
                if found && offset < current.fields.count && current.fields[offset].type != .UNDEFINED {
                    setter_value := current.fields[offset];
                    if setter_value.type == .FUNCTION || setter_value.type == .NATIVE_FUNCTION {
                        this_value := Value.{ type = .OBJECT, object = object };
                        call_arguments: [1] Value = .[ value ];
                        call_value(vm, this_value, setter_value, call_arguments);
                        return;
                    }
                }
                getter_name := tprint("%__getter__", name);
                offset_getter, found_getter := shape_lookup_property(current.shape, getter_name, -1);
                if found_getter && offset_getter < current.fields.count && current.fields[offset_getter].type != .UNDEFINED {
                    return;
                }
            }
            current = current.prototype;
        }
    }

    if parsed_digit_index >= 0 {
        parsed := parsed_digit_index;
        if object.kind == .ARRAY {
            if parsed >= 0 && parsed < 4294967295 {
                if cast(u32) (parsed + 1) > object.array_length {
                    object.array_length = cast(u32) (parsed + 1);
                }
            }
        }

        if is_typed_array(object.kind) {
            length := get_typed_array_length(object);
            if parsed >= 0 && parsed < length {
                set_typed_array_element(object, parsed, value_to_number(value));
            }
            return;
        }

        if parsed >= 0 && parsed < 1048576 {
            while object.elements.count <= parsed array_add(*object.elements, .{});

            object.elements[parsed] = value;

            if object.mapped_registers_data && parsed < object.mapped_parameter_count {
                object.mapped_registers_data[parsed] = value;
            }

            write_barrier(vm, object, value);

            return;
        }
    }

    if object.kind == .GLOBAL_PROXY && !is_internal_property_key(name) {
        if name == "Infinity" || name == "NaN" || name == "undefined" return;

        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if !is_own && global_has_own_property(vm, object, name) {
            writable, _, _ := get_global_property_attributes(vm, object, name);
            if !writable return;
        }

        found_existing, existing_index := get_global_index(vm, name);
        is_new_property := !found_existing || target_realm.globals[existing_index].type == .EMPTY;

        index := get_or_add_global_index(vm, name);
        target_realm.globals[index] = value;

        if !is_own && is_new_property {
            set_global_property_attributes(vm, object, name, writable = true, enumerable = true, configurable = true);
        }
        return;
    }


    if name == "@@Symbol.toStringTag" || ((object == vm.async_generator_prototype || object == vm.generator_prototype || object == vm.iterator_prototype) && name == "constructor") {
        if object.shape {
            offset, found := shape_lookup_property(object.shape, name, -1);
            if found return;
        }
    }

    if name == "length" || name == "name" {
        current := object;
        is_function := false;
        while current {
            if current == vm.function_prototype {
                is_function = true;
                break;
            }
            current = current.prototype;
        }
        if is_function {
            if object.shape {
                offset, found := shape_lookup_property(object.shape, name, -1);
                if found return;
            }
        }
    }

    if name == "prototype" {
        is_native_function := false;
        if object.realm {
            for global_value: object.realm.globals {
                if global_value.type == .NATIVE_FUNCTION && global_value.object == object {
                    is_native_function = true;
                    break;
                }
            }
        }
        if !is_native_function && vm.async_function_constructor_object && object == vm.async_function_constructor_object {
            is_native_function = true;
        }
        if is_native_function {
            if object.shape {
                offset, found := shape_lookup_property(object.shape, name, -1);
                if found return;
            }
        }
    }

    if !is_own && !starts_with(name, "attr_") && object.shape && object.shape.has_attributes {
        offset_writable, found_writable := shape_lookup_property(object.shape, make_attr_name("attr_writable_", name), -1);
        if found_writable && offset_writable < object.fields.count && object.fields[offset_writable].type == .BOOLEAN && !object.fields[offset_writable].boolean {
            return;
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

add_instance_method :: (vm: *Vm, prototype: *Gc_Object, name: string, function: Native_Function, length: float64 = 0.0) {
    function_object := allocate_object(vm);
    function_object.prototype = vm.function_prototype;
    function_object.is_not_constructor = true;
    set_object_property(vm, function_object, "name", .{ type = .STRING, s = name });
    set_object_property(vm, function_object, "length", .{ type = .NUMBER, number = length });

    value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = function,
        object          = function_object,
    };

    set_object_property(vm, prototype, name, value);
    set_object_property(vm, prototype, make_attr_name("attr_enumerable_", name), .{ type = .BOOLEAN, boolean = false });
}

add_static_method :: (vm: *Vm, object: *Gc_Object, name: string, function: Native_Function, length: float64 = 0.0) {
    function_object := allocate_object(vm);
    function_object.prototype = vm.function_prototype;
    function_object.is_not_constructor = true;
    set_object_property(vm, function_object, "name", .{ type = .STRING, s = name });
    set_object_property(vm, function_object, "length", .{ type = .NUMBER, number = length });

    value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = function,
        object          = function_object,
    };

    set_object_property(vm, object, name, value);
    set_object_property(vm, object, make_attr_name("attr_enumerable_", name), .{ type = .BOOLEAN, boolean = false });
}

add_static_property :: (vm: *Vm, object: *Gc_Object, name: string, value: Value, writable: bool = true, enumerable: bool = false, configurable: bool = true) {
    set_object_property(vm, object, name, value);
    if !enumerable {
        set_object_property(vm, object, make_attr_name("attr_enumerable_", name), .{ type = .BOOLEAN, boolean = false });
    }
    if !writable {
        set_object_property(vm, object, make_attr_name("attr_writable_", name), .{ type = .BOOLEAN, boolean = false });
    }
    if !configurable {
        set_object_property(vm, object, make_attr_name("attr_configurable_", name), .{ type = .BOOLEAN, boolean = false });
    }
}

transition_shape :: (vm: *Vm, current_shape: *Shape, property_name: string) -> *Shape, int {
    next_shape_pointer := table_find_pointer(*current_shape.transitions, property_name);
    if next_shape_pointer return next_shape_pointer.*, current_shape.next_offset;

    if current_shape.property_names.count > 2048 {
        throw_exception(vm, "Pulsar Limit: Objects cannot have more than 2048 properties (Dictionary mode not implemented)");
        return current_shape, 0;
    }

    push_allocator(context.default_allocator);

    new_shape := New(Shape);
    new_shape.has_attributes = current_shape.has_attributes || starts_with(property_name, "attr_");
    new_shape.has_accessors  = current_shape.has_accessors  || ends_with(property_name, "__getter__") || ends_with(property_name, "__setter__");

    array_add(*vm.shapes, new_shape);

    array_reserve(*new_shape.property_names, current_shape.property_names.count + 1);

    for current_shape.property_names {
        array_add(*new_shape.property_names, it);
    }

    allocated_name := copy_string(property_name,, context.default_allocator);
    array_add(*new_shape.property_names, allocated_name);

    for property_offset, property_name_key: current_shape.property_offsets {
        table_set(*new_shape.property_offsets, property_name_key, property_offset);
    }
    table_set(*new_shape.property_offsets, allocated_name, current_shape.next_offset);

    offset := current_shape.next_offset;
    new_shape.next_offset = offset + 1;

    table_set(*current_shape.transitions, allocated_name, new_shape);

    return new_shape, offset;
}

shape_lookup_property :: inline (shape: *Shape, property_name: string, imm: int = -1) -> int, bool {
    if imm >= 0 {
        if imm >= shape.fast_offsets.count {
            old_count := shape.fast_offsets.count;

            array_resize(*shape.fast_offsets, imm + 1);

            for offset_index: old_count..shape.fast_offsets.count - 1 shape.fast_offsets[offset_index] = -1;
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

get_symbol_string_key :: (symbol_value: *Value, vm: *Vm = null) -> string {
    description := "";
    if symbol_value.symbol_object && symbol_value.symbol_object.primitive_value.type == .STRING {
        description = symbol_value.symbol_object.primitive_value.s;
    }
    key: string;
    if description.count > 0 && starts_with(description, "Symbol.") {
        key = tprint("@@%", description);
    } else {
        key = tprint("@@%_%", symbol_value.symbol_object, description);
    }
    if vm {
        table_set(*vm.symbol_values_by_key, copy_string(key), symbol_value.*);
    }
    return key;
}

get_symbol_string_key :: (vm: *Vm, symbol_value: *Value) -> string {
    return get_symbol_string_key(symbol_value, vm);
}

is_constructor :: (vm: *Vm, value: Value) -> bool {
    if value.type == .FUNCTION {
        if !value.function.function return false;
        flags := value.function.function.flags;
        if (flags & .ASYNC) || (flags & .ARROW) || (flags & .GENERATOR) return false;
        return true;
    }
    if value.type == .NATIVE_FUNCTION {
        if value.object && value.object.is_not_constructor return false;
        return true;
    }
    if value.type == .OBJECT && value.object {
        if value.object.kind == .PROXY return !value.object.is_not_constructor;
    }
    return false;
}

is_callable_value :: (vm: *Vm, value: Value) -> bool {
    if value.type == .FUNCTION || value.type == .NATIVE_FUNCTION return true;
    if value.type == .OBJECT && value.object && value.object.kind == .PROXY return value.object.is_callable;
    return false;
}

is_array_value :: (vm: *Vm, value: Value) -> (ok: bool, is_array: bool) {
    if value.type == .ARRAY return true, true;
    if value.type != .OBJECT || !value.object return true, false;

    target_object := value.object;
    if target_object.kind == .ARRAY return true, true;
    if target_object.kind == .PROXY {
        offset_handler, found_handler := shape_lookup_property(target_object.shape, "handler", -1);
        offset_target, found_target   := shape_lookup_property(target_object.shape, "target", -1);
        if !found_handler || !found_target || offset_handler >= target_object.fields.count || offset_target >= target_object.fields.count {
            throw_exception(vm, "TypeError: Cannot perform 'IsArray' on a proxy that has been revoked");
            return false, false;
        }
        handler := target_object.fields[offset_handler];
        target  := target_object.fields[offset_target];
        if handler.type == .NULL || handler.type == .UNDEFINED {
            throw_exception(vm, "TypeError: Cannot perform 'IsArray' on a proxy that has been revoked");
            return false, false;
        }
        ok, is_array := is_array_value(vm, target);
        return ok, is_array;
    }
    return true, false;
}

create_iterator_result_object :: (vm: *Vm, value: Value, done: bool) -> Value {
    result_object := allocate_object(vm);
    result_object.prototype = vm.object_prototype;
    set_object_property(vm, result_object, "value", value);
    set_object_property(vm, result_object, "done", Value.{ type = .BOOLEAN, boolean = done });
    return Value.{ type = .OBJECT, object = result_object };
}

get_prototype_from_constructor :: (vm: *Vm, new_target: Value, default_prototype: *Gc_Object, intrinsic_name: string = "") -> (success: bool, prototype: *Gc_Object) {
    new_target_object: *Gc_Object;

    if new_target.type == .OBJECT || new_target.type == .FUNCTION || new_target.type == .NATIVE_FUNCTION {
        new_target_object = new_target.object;
    }

    if new_target_object {
        found, prototype_value := lookup_property(vm, new_target_object, "prototype");

        if vm.has_exception return false, null;

        if found && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) && prototype_value.object {
            return true, prototype_value.object;
        }

        if intrinsic_name.count > 0 {
            target_realm := ifx new_target_object.realm then new_target_object.realm else vm.current_realm;
            if target_realm {
                found_global, global_index := get_global_index(vm, intrinsic_name);
                if found_global && global_index < target_realm.globals.count && target_realm.globals[global_index].type != .EMPTY {
                    constructor_value := target_realm.globals[global_index];
                    if (constructor_value.type == .OBJECT || constructor_value.type == .FUNCTION || constructor_value.type == .NATIVE_FUNCTION) && constructor_value.object {
                        found_constructor_prototype, constructor_prototype_value := lookup_property(vm, constructor_value.object, "prototype");
                        if found_constructor_prototype && (constructor_prototype_value.type == .OBJECT || constructor_prototype_value.type == .ARRAY) && constructor_prototype_value.object {
                            return true, constructor_prototype_value.object;
                        }
                    }
                }
            }
        }
    }

    return true, default_prototype;
}

parse_string_to_bigint :: (string_input: string) -> s64, bool {
    trimmed_string := trim(string_input);
    if trimmed_string.count == 0 return 0, true;

    if trimmed_string.count >= 2 && trimmed_string[0] == "0" {
        character := trimmed_string[1];
        if character == "b" || character == "B" {
            digits := trimmed_string;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for digit_index: 0..digits.count-1 {
                digit_character := digits[digit_index];

                if digit_character < "0" || digit_character > "1" return 0, false;

                result = result * 2 + (cast(u64) (digit_character - "0"));
            }

            return cast,no_check(s64) result, true;
        } else if character == "o" || character == "O" {
            digits := trimmed_string;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for digit_index: 0..digits.count-1 {
                digit_character := digits[digit_index];

                if digit_character < "0" || digit_character > "7" return 0, false;

                result = result * 8 + (cast(u64) (digit_character - "0"));
            }

            return cast,no_check(s64) result, true;
        } else if character == "x" || character == "X" {
            digits := trimmed_string;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for digit_index: 0..digits.count-1 {
                digit_character := digits[digit_index];

                digit_value: u64 = 0;
                if digit_character >= "0" && digit_character <= "9" {
                    digit_value = cast(u64) (digit_character - "0");
                } else if digit_character >= "a" && digit_character <= "f" {
                    digit_value = cast(u64) (digit_character - "a" + 10);
                } else if digit_character >= "A" && digit_character <= "F" {
                    digit_value = cast(u64) (digit_character - "A" + 10);
                } else {
                    return 0, false;
                }

                result = result * 16 + digit_value;
            }

            return cast,no_check(s64) result, true;
        }
    }

    is_negative := false;
    current_index := 0;

    if trimmed_string[0] == "-" {
        is_negative = true;
        current_index += 1;
    } else if trimmed_string[0] == "+" {
        current_index += 1;
    }

    if current_index >= trimmed_string.count return 0, false;

    result: u64 = 0;

    for digit_index: current_index..trimmed_string.count-1 {
        digit_character := trimmed_string[digit_index];

        if digit_character < "0" || digit_character > "9" return 0, false;

        result = result * 10 + (cast(u64) (digit_character - "0"));
    }

    if is_negative {
        signed_result := -(cast,no_check(s64) result);
        return signed_result, true;
    }

    return cast,no_check(s64) result, true;
}

#if !(EXTENSIONS & .OBJECT) {
    object_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool = false) -> Value {
        return .{ type = .UNDEFINED };
    }
    object_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool = false) -> Value {
        return .{ type = .STRING, s = "[object Object]" };
    }
}

#if !(EXTENSIONS & .PROMISE) {
    allocate_promise :: (vm: *Vm, prototype: *Gc_Object = null) -> Value {
        return .{ type = .UNDEFINED };
    }
    promise_reject_inner :: (vm: *Vm, promise_value: Value, reason: Value) {}
    promise_resolve_inner :: (vm: *Vm, promise_value: Value, result: Value) {}
    promise_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_async := false) -> Value {
        return .{ type = .UNDEFINED };
    }
    promise_then :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool = false) -> Value {
        return .{ type = .UNDEFINED };
    }
}

iterator_close :: (vm: *Vm, iterator: Value) {
    if iterator.type != .OBJECT || !iterator.object return;

    found_return, return_method := lookup_property(vm, iterator.object, "return");
    if !found_return || (return_method.type != .FUNCTION && return_method.type != .NATIVE_FUNCTION) return;

    if vm.has_exception {
        saved_exception       := vm.exception;
        saved_stack_trace     := vm.stack_trace;
        saved_has_stack_trace := vm.has_stack_trace;

        vm.has_exception = false;
        vm.exception = .{};
        vm.stack_trace = "";
        vm.has_stack_trace = false;

        call_value(vm, iterator, return_method, .[]);

        vm.has_exception   = true;
        vm.exception       = saved_exception;
        vm.stack_trace     = saved_stack_trace;
        vm.has_stack_trace = saved_has_stack_trace;
    } else {
        call_value(vm, iterator, return_method, .[]);
    }
}

can_be_held_weakly :: (value: Value) -> bool {
    if value.type == .OBJECT || value.type == .ARRAY || value.type == .FUNCTION || value.type == .NATIVE_FUNCTION || value.type == .SYMBOL || value.type == .GENERATOR {
        return true;
    }
    return false;
}
