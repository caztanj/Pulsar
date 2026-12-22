#scope_module

init_vm_number :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Number", number_constructor, *vm.number_prototype, length = 1.0);
    if object {
        prototype.kind = .NUMBER_WRAPPER;
        prototype.primitive_value = .{ type = .NUMBER, number = 0.0 };

        add_instance_method(vm, prototype, "toString", number_to_string);
        add_instance_method(vm, prototype, "valueOf",  number_value_of);
        add_instance_method(vm, prototype, "toFixed",  number_to_fixed);

        add_static_property(vm, object, "EPSILON",           .{ type = .NUMBER, number = 2.220446049250313e-16   }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "MAX_SAFE_INTEGER",  .{ type = .NUMBER, number = 9007199254740991.0      }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "MAX_VALUE",         .{ type = .NUMBER, number = 1.7976931348623157e+308 }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "MIN_SAFE_INTEGER",  .{ type = .NUMBER, number = -9007199254740991.0     }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "MIN_VALUE",         .{ type = .NUMBER, number = 4.9406564584124654e-324 }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "NaN",               .{ type = .NUMBER, number = not_a_number_value      }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "NEGATIVE_INFINITY", .{ type = .NUMBER, number = negative_infinity_value }, writable = false, enumerable = false, configurable = false);
        add_static_property(vm, object, "POSITIVE_INFINITY", .{ type = .NUMBER, number = positive_infinity_value }, writable = false, enumerable = false, configurable = false);

        add_static_method(vm, object, "isFinite",      number_is_finite);
        add_static_method(vm, object, "isInteger",     number_is_integer);
        add_static_method(vm, object, "isNaN",         number_is_nan_static);
        add_static_method(vm, object, "isSafeInteger", number_is_safe_integer);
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

    parse_int_value: Value;
    parse_float_value: Value;

    add_global_object(vm, "parseInt",   number_parse_int,   length = 2.0, has_prototype = false);
    found_parse_int, parse_int_index := get_global_index(vm, "parseInt");
    if found_parse_int parse_int_value = vm.current_realm.globals[parse_int_index];

    add_global_object(vm, "parseFloat", number_parse_float, length = 1.0, has_prototype = false);
    found_parse_float, parse_float_index := get_global_index(vm, "parseFloat");
    if found_parse_float parse_float_value = vm.current_realm.globals[parse_float_index];

    add_global_object(vm, "isNaN",      global_is_nan,       length = 1.0, has_prototype = false);
    add_global_object(vm, "isFinite",   global_is_finite,    length = 1.0, has_prototype = false);

    if object {
        add_static_property(vm, object, "parseInt",   parse_int_value,   writable = true, enumerable = false, configurable = true);
        add_static_property(vm, object, "parseFloat", parse_float_value, writable = true, enumerable = false, configurable = true);
    }
}

#scope_file

global_is_finite :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    number_value := abstract_to_number(vm, arguments[0]);
    if vm.has_exception return .{};

    is_finite := number_value != positive_infinity_value && number_value != negative_infinity_value && number_value == number_value;

    return .{ type = .BOOLEAN, boolean = is_finite };
}

global_is_nan :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = true };

    number_value := abstract_to_number(vm, arguments[0]);
    if vm.has_exception return .{};

    bit_representation := (cast(*u64) *number_value).*;
    is_nan_value := (bit_representation & 0x7FF0000000000000) == 0x7FF0000000000000 && (bit_representation & 0x000FFFFFFFFFFFFF) != 0;

    return .{ type = .BOOLEAN, boolean = is_nan_value };
}

number_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    number_value: float64 = 0.0;

    if arguments.count > 0 {
        argument := arguments[0];
        primitive_value := to_primitive(vm, argument, .NUMBER);
        if vm.has_exception return .{};

        if primitive_value.type == .BIGINT {
            number_value = big_int_to_float64(primitive_value.big_integer);
        } else {
            number_value = abstract_to_number(vm, primitive_value);
            if vm.has_exception return .{};
        }
    }

    if is_new {
        ok, prototype := get_prototype_from_constructor(vm, this, vm.number_prototype, "Number");
        if !ok return .{};

        number_object := allocate_object(vm);

        number_object.kind            = .NUMBER_WRAPPER;
        number_object.primitive_value = .{ type = .NUMBER, number = number_value };
        number_object.prototype       = prototype;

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

    bit_representation := (cast(*u64) *value.number).*;

    is_nan_value := (bit_representation & 0x7FF0000000000000) == 0x7FF0000000000000 && (bit_representation & 0x000FFFFFFFFFFFFF) != 0;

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

javascript_parse_float :: (input_string: string) -> float64 {
    index := 0;
    while index < input_string.count {
        code_point, length := decode_utf8_character(input_string, index);
        if is_ecma_whitespace_or_line_terminator(code_point) {
            index += length;
        } else {
            break;
        }
    }

    if index >= input_string.count return not_a_number_value;

    rest := slice(input_string, index, input_string.count - index);
    if !rest return not_a_number_value;

    sign := 1.0;
    if rest[0] == #char "-" {
        sign = -1.0;
        rest = slice(rest, 1, rest.count - 1);
    } else if rest[0] == #char "+" {
        rest = slice(rest, 1, rest.count - 1);
    }

    if !rest return not_a_number_value;

    if starts_with(rest, "Infinity") {
        return ifx sign < 0 then negative_infinity_value else positive_infinity_value;
    }

    if rest[0] == #char "." {
        if rest.count < 2 || rest[1] < #char "0" || rest[1] > #char "9" return not_a_number_value;
    } else if rest[0] < #char "0" || rest[0] > #char "9" {
        return not_a_number_value;
    }

    parsed_value, success, _ := string_to_float64(rest);
    if !success return not_a_number_value;

    if parsed_value == 0.0 {
        return ifx sign < 0 then -0.0 else 0.0;
    }

    return sign * parsed_value;
}

number_parse_float :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = not_a_number_value };

    input_string := abstract_to_string(vm, arguments[0]);
    if vm.has_exception return .{};

    return .{ type = .NUMBER, number = javascript_parse_float(input_string) };
}

javascript_parse_int :: (input_string: string, radix: int) -> float64 {
    index := 0;
    while index < input_string.count {
        code_point, length := decode_utf8_character(input_string, index);
        if is_ecma_whitespace_or_line_terminator(code_point) {
            index += length;
        } else {
            break;
        }
    }

    if index >= input_string.count return not_a_number_value;

    sign := 1.0;
    if input_string[index] == #char "-" {
        sign = -1.0;
        index += 1;
    } else if input_string[index] == #char "+" {
        index += 1;
    }

    radix_base := radix;
    if radix_base == 0 {
        if index + 1 < input_string.count && input_string[index] == #char "0" && (input_string[index+1] == #char "x" || input_string[index+1] == #char "X") {
            radix_base = 16;
        } else {
            radix_base = 10;
        }
    }

    if radix_base == 16 && index + 1 < input_string.count && input_string[index] == #char "0" && (input_string[index+1] == #char "x" || input_string[index+1] == #char "X") {
        index += 2;
    }

    if radix_base < 2 || radix_base > 36 return not_a_number_value;

    accumulator: float64 = 0.0;
    has_digit := false;

    while index < input_string.count {
        character := input_string[index];
        digit := -1;
        if character >= #char "0" && character <= #char "9" {
            digit = character - #char "0";
        } else if character >= #char "a" && character <= #char "z" {
            digit = 10 + (character - #char "a");
        } else if character >= #char "A" && character <= #char "Z" {
            digit = 10 + (character - #char "A");
        }

        if digit < 0 || digit >= radix_base break;

        has_digit = true;
        accumulator = accumulator * cast(float64) radix_base + cast(float64) digit;
        index += 1;
    }

    if !has_digit return not_a_number_value;

    return sign * accumulator;
}

number_parse_int :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .NUMBER, number = not_a_number_value };

    input_string := abstract_to_string(vm, arguments[0]);
    if vm.has_exception return .{};

    radix := 0;
    if arguments.count > 1 && arguments[1].type != .UNDEFINED {
        radix_number := abstract_to_number(vm, arguments[1]);
        if vm.has_exception return .{};
        radix = cast(int) to_int32(radix_number);
    }

    if radix != 0 && (radix < 2 || radix > 36) {
        return .{ type = .NUMBER, number = not_a_number_value };
    }

    parsed_value := javascript_parse_int(input_string, radix);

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
    if isnan(number_value) {
        result_string = "NaN";
    } else if isinf(number_value) {
        if number_value > 0 {
            result_string = "Infinity";
        } else {
            result_string = "-Infinity";
        }
    } else if radix == 10 {
        result_string = format_js_number(number_value);
    } else {
        result_string = sprint("%", formatInt(cast(s64) number_value, base = cast(u32) radix),, temp);
    }

    allocated_string := allocate_string(vm, result_string);
    return .{ type = .STRING, s = allocated_string };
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

    result_string := sprint("%", formatFloat(number_value, width = 0, trailing_width = cast(s32) fraction_digits, zero_removal = .NO),, temp);
    alloc_str := allocate_string(vm, result_string);

    return .{ type = .STRING, s = alloc_str };
}
