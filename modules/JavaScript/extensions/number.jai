init_vm_number :: (vm: *Vm) {
    found, index := get_global_index(vm, "Number");

    if !vm.number_prototype {
        vm.number_prototype = allocate_object(vm);
        vm.number_prototype.prototype = vm.object_prototype;

        add_instance_method(vm, vm.number_prototype, "toString", number_to_string);
        add_instance_method(vm, vm.number_prototype, "valueOf",  number_value_of);
        add_instance_method(vm, vm.number_prototype, "toFixed",  number_to_fixed);
    }

    if found {
        vm.current_realm.globals[index].type            = .NATIVE_FUNCTION;
        vm.current_realm.globals[index].native_function = number_constructor;

        number_object := allocate_object(vm);
        vm.current_realm.globals[index].object = number_object;

        add_static_property(vm, number_object, "EPSILON",           .{ type = .NUMBER, number = 2.220446049250313e-16   });
        add_static_property(vm, number_object, "MAX_SAFE_INTEGER",  .{ type = .NUMBER, number = 9007199254740991.0      });
        add_static_property(vm, number_object, "MAX_VALUE",         .{ type = .NUMBER, number = 1.7976931348623157e+308 });
        add_static_property(vm, number_object, "MIN_SAFE_INTEGER",  .{ type = .NUMBER, number = -9007199254740991.0     });
        add_static_property(vm, number_object, "MIN_VALUE",         .{ type = .NUMBER, number = 4.9406564584124654e-324 });
        add_static_property(vm, number_object, "NaN",               .{ type = .NUMBER, number = not_a_number_value      });
        add_static_property(vm, number_object, "NEGATIVE_INFINITY", .{ type = .NUMBER, number = negative_infinity_value });
        add_static_property(vm, number_object, "POSITIVE_INFINITY", .{ type = .NUMBER, number = positive_infinity_value });

        add_static_method(vm, number_object, "isFinite",      number_is_finite);
        add_static_method(vm, number_object, "isInteger",     number_is_integer);
        add_static_method(vm, number_object, "isNaN",         number_is_nan_static);
        add_static_method(vm, number_object, "isSafeInteger", number_is_safe_integer);
        add_static_method(vm, number_object, "parseFloat",    number_parse_float);
        add_static_method(vm, number_object, "parseInt",      number_parse_int);

        prototype_value := Value.{
            type   = .OBJECT,
            object = vm.number_prototype,
        };

        add_static_property(vm, number_object, "prototype", prototype_value);
        add_static_property(vm, vm.number_prototype, "constructor", vm.current_realm.globals[index]);
    }

    found_infinity, infinity_index := get_global_index(vm, "Infinity");
    if found_infinity {
        vm.current_realm.globals[infinity_index].type   = .NUMBER;
        vm.current_realm.globals[infinity_index].number = 1.0 / zero_value_for_division;
    }

    found_nan, nan_index := get_global_index(vm, "NaN");
    if found_nan {
        vm.current_realm.globals[nan_index].type = .NUMBER;
        vm.current_realm.globals[nan_index].number = not_a_number_value;
    }

    found_parse_int, parse_int_idx := get_global_index(vm, "parseInt");
    if found_parse_int {
        obj := allocate_object(vm); obj.prototype = vm.function_prototype;
        vm.current_realm.globals[parse_int_idx] = .{ type = .NATIVE_FUNCTION, native_function = number_parse_int, object = obj };
    }
    found_parse_float, parse_float_idx := get_global_index(vm, "parseFloat");
    if found_parse_float {
        obj := allocate_object(vm); obj.prototype = vm.function_prototype;
        vm.current_realm.globals[parse_float_idx] = .{ type = .NATIVE_FUNCTION, native_function = number_parse_float, object = obj };
    }
    found_is_nan, is_nan_idx := get_global_index(vm, "isNaN");
    if found_is_nan {
        obj := allocate_object(vm); obj.prototype = vm.function_prototype;
        vm.current_realm.globals[is_nan_idx] = .{ type = .NATIVE_FUNCTION, native_function = number_is_nan_static, object = obj };
    }
    found_is_finite, is_finite_idx := get_global_index(vm, "isFinite");
    if found_is_finite {
        obj := allocate_object(vm); obj.prototype = vm.function_prototype;
        vm.current_realm.globals[is_finite_idx] = .{ type = .NATIVE_FUNCTION, native_function = number_is_finite, object = obj };
    }
}

number_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    number_value: float64 = 0.0;

    if arguments.count > 0 {
        number_value = abstract_to_number(vm, arguments[0]);
        if vm.has_exception return .{};
    }

    if is_new {
        number_object := allocate_object(vm);

        number_object.kind            = .NUMBER_WRAPPER;
        number_object.primitive_value = .{ type = .NUMBER, number = number_value };
        number_object.prototype       = vm.number_prototype;

        return .{ type = .OBJECT, object = number_object };
    }

    return .{ type = .NUMBER, number = number_value };
}

number_is_finite :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    value := arguments[0];

    if value.type != .NUMBER return .{ type = .BOOLEAN, boolean = false };

    is_finite := value.number != positive_infinity_value && value.number != negative_infinity_value && value.number == value.number;

    return .{ type = .BOOLEAN, boolean = is_finite };
}

number_is_integer :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    value := arguments[0];

    if value.type != .NUMBER return .{ type = .BOOLEAN, boolean = false };

    number := value.number;
    if number != number return .{ type = .BOOLEAN, boolean = false };

    zero_value_for_division := 0.0;
    if number == 1.0 / zero_value_for_division || number == -1.0 / zero_value_for_division return .{ type = .BOOLEAN, boolean = false };

    is_integer := floor(number) == number;

    return .{ type = .BOOLEAN, boolean = is_integer };
}

number_is_nan_static :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    value := arguments[0];

    if value.type != .NUMBER return .{ type = .BOOLEAN, boolean = false };

    u := (cast(*u64) *value.number).*;

    is_nan_value := (u & 0x7FF0000000000000) == 0x7FF0000000000000 && (u & 0x000FFFFFFFFFFFFF) != 0;

    return .{ type = .BOOLEAN, boolean = is_nan_value };
}

number_is_safe_integer :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    value := arguments[0];

    if value.type != .NUMBER return .{ type = .BOOLEAN, boolean = false };

    number := value.number;
    if number != number return .{ type = .BOOLEAN, boolean = false };

    is_safe := floor(number) == number && abs(number) <= 9007199254740991.0;

    return .{ type = .BOOLEAN, boolean = is_safe };
}

number_parse_float :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = not_a_number_value };

    input_string := value_to_string(vm, arguments[0]);

    return .{ type = .NUMBER, number = string_to_float64(input_string) };
}

js_parse_int :: (str: string, radix: int) -> float64 {
    i := 0;
    while i < str.count {
        c := str[i];
        if c == #char " " || c == #char "\t" || c == #char "\n" || c == #char "\r" || c == 0x0B || c == 0x0C || c == 0xA0 {
            i += 1;
        } else {
            break;
        }
    }

    if i >= str.count return not_a_number_value;

    sign := 1.0;
    if str[i] == #char "-" {
        sign = -1.0;
        i += 1;
    } else if str[i] == #char "+" {
        i += 1;
    }

    R := radix;
    if R == 0 {
        if i + 1 < str.count && str[i] == #char "0" && (str[i+1] == #char "x" || str[i+1] == #char "X") {
            R = 16;
        } else {
            R = 10;
        }
    }

    if R == 16 && i + 1 < str.count && str[i] == #char "0" && (str[i+1] == #char "x" || str[i+1] == #char "X") {
        i += 2;
    }

    if R < 2 || R > 36 return not_a_number_value;

    accum: float64 = 0.0;
    has_digit := false;

    while i < str.count {
        c := str[i];
        digit := -1;
        if c >= #char "0" && c <= #char "9" {
            digit = c - #char "0";
        } else if c >= #char "a" && c <= #char "z" {
            digit = 10 + (c - #char "a");
        } else if c >= #char "A" && c <= #char "Z" {
            digit = 10 + (c - #char "A");
        }

        if digit < 0 || digit >= R break;

        has_digit = true;
        accum = accum * cast(float64) R + cast(float64) digit;
        i += 1;
    }

    if !has_digit return not_a_number_value;

    return sign * accum;
}

number_parse_int :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = not_a_number_value };

    input_string := value_to_string(vm, arguments[0]);

    radix := 0;
    if arguments.count > 1 && arguments[1].type != .UNDEFINED {
        radix_number := value_to_number(arguments[1]);
        if !isnan(radix_number) {
            radix = cast(int) radix_number;
        }
    }

    if radix != 0 && (radix < 2 || radix > 36) {
        return .{ type = .NUMBER, number = not_a_number_value };
    }

    parsed_value := js_parse_int(input_string, radix);

    return .{ type = .NUMBER, number = parsed_value };
}

number_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    number_value: float64 = 0.0;

    if this.type == .NUMBER {
        number_value = this.number;
    } else if this.type == .OBJECT && (this.object.kind == .PLAIN || this.object.kind == .NUMBER_WRAPPER) && this.object.primitive_value.type == .NUMBER {
        number_value = this.object.primitive_value.number;
    }

    radix := 10;
    if arguments.count > 0 && arguments[0].type != .UNDEFINED {
        radix_value := value_to_number(arguments[0]);
        if isnan(radix_value) {
            radix = 0;
        } else {
            radix = cast(int) radix_value;
        }
    }

    if radix < 2 || radix > 36 {
        throw_exception(vm, "RangeError: toString() radix argument must be between 2 and 36");
        return .{};
    }

    result_string := "";
    if radix == 10 {
        result_string = sprint("%", number_value);
    } else {
        result_string = sprint("%", formatInt(cast(s64) number_value, base = cast(u32) radix));
    }

    table_set(*vm.allocated_strings, result_string.data, .{ s = result_string, marked = false });

    return .{ type = .STRING, s = result_string };
}

number_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .NUMBER return this;

    if this.type == .OBJECT && (this.object.kind == .PLAIN || this.object.kind == .NUMBER_WRAPPER) && this.object.primitive_value.type == .NUMBER {
        return this.object.primitive_value;
    }

    return this;
}

number_to_fixed :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    number_value: float64 = 0.0;

    if this.type == .NUMBER {
        number_value = this.number;
    } else if this.type == .OBJECT && this.object.primitive_value.type == .NUMBER {
        number_value = this.object.primitive_value.number;
    }

    if isnan(number_value) {
        return .{ type = .STRING, s = "NaN" };
    }

    if isinf(number_value) {
        if number_value > 0 return .{ type = .STRING, s = "Infinity" };
        else return .{ type = .STRING, s = "-Infinity" };
    }

    if number_value == 0 {
        number_value = 0.0;
    }

    fraction_digits := 0;
    if arguments.count > 0 {
        fraction_digits_value := value_to_number(arguments[0]);
        if isnan(fraction_digits_value) {
            fraction_digits = 0;
        } else {
            fraction_digits = cast(int) fraction_digits_value;
        }
    }

    if fraction_digits < 0 || fraction_digits > 100 {
        throw_exception(vm, "RangeError: toFixed() digits argument must be between 0 and 100");
        return .{};
    }

    result_string := sprint("%", formatFloat(number_value, width = 0, trailing_width = cast(s32) fraction_digits, zero_removal = .NO));

    table_set(*vm.allocated_strings, result_string.data, .{ s = result_string, marked = false });

    return .{ type = .STRING, s = result_string };
}