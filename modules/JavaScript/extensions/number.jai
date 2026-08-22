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

    parse_int_val: Value;
    parse_float_val: Value;

    add_global_object(vm, "parseInt",   number_parse_int,   length = 2.0, has_prototype = false);
    found_pi, pi_idx := get_global_index(vm, "parseInt");
    if found_pi parse_int_val = vm.current_realm.globals[pi_idx];

    add_global_object(vm, "parseFloat", number_parse_float, length = 1.0, has_prototype = false);
    found_pf, pf_idx := get_global_index(vm, "parseFloat");
    if found_pf parse_float_val = vm.current_realm.globals[pf_idx];

    add_global_object(vm, "isNaN",      global_is_nan,       length = 1.0, has_prototype = false);
    add_global_object(vm, "isFinite",   global_is_finite,    length = 1.0, has_prototype = false);

    if object {
        add_static_property(vm, object, "parseInt",   parse_int_val,   writable = true, enumerable = false, configurable = true);
        add_static_property(vm, object, "parseFloat", parse_float_val, writable = true, enumerable = false, configurable = true);
    }
}

global_is_finite :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = false };

    num := abstract_to_number(vm, arguments[0]);
    if vm.has_exception return .{};

    is_finite := num != positive_infinity_value && num != negative_infinity_value && num == num;

    return .{ type = .BOOLEAN, boolean = is_finite };
}

global_is_nan :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .BOOLEAN, boolean = true };

    num := abstract_to_number(vm, arguments[0]);
    if vm.has_exception return .{};

    u := (cast(*u64) *num).*;
    is_nan_value := (u & 0x7FF0000000000000) == 0x7FF0000000000000 && (u & 0x000FFFFFFFFFFFFF) != 0;

    return .{ type = .BOOLEAN, boolean = is_nan_value };
}

number_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    number_value: float64 = 0.0;

    if arguments.count > 0 {
        arg := arguments[0];
        prim := to_primitive(vm, arg, .NUMBER);
        if vm.has_exception return .{};

        if prim.type == .BIGINT {
            number_value = cast(float64) prim.bigint_val;
        } else {
            number_value = abstract_to_number(vm, prim);
            if vm.has_exception return .{};
        }
    }

    if is_new {
        ok, proto := get_prototype_from_constructor(vm, this, vm.number_prototype, "Number");
        if !ok return .{};

        number_object := allocate_object(vm);

        number_object.kind            = .NUMBER_WRAPPER;
        number_object.primitive_value = .{ type = .NUMBER, number = number_value };
        number_object.prototype       = proto;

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

decode_utf8_char :: (s: string, index: int) -> codepoint: u32, len: int {
    if index >= s.count return 0, 0;
    b0 := s[index];
    if b0 < 0x80 {
        return cast(u32) b0, 1;
    } else if (b0 & 0xE0) == 0xC0 {
        if index + 1 >= s.count return 0, 1;
        b1 := s[index + 1];
        b0_32: u32 = b0 & 0x1F;
        b1_32: u32 = b1 & 0x3F;
        cp := (b0_32 << 6) | b1_32;
        return cp, 2;
    } else if (b0 & 0xF0) == 0xE0 {
        if index + 2 >= s.count return 0, 1;
        b1 := s[index + 1];
        b2 := s[index + 2];
        b0_32: u32 = b0 & 0x0F;
        b1_32: u32 = b1 & 0x3F;
        b2_32: u32 = b2 & 0x3F;
        cp := (b0_32 << 12) | (b1_32 << 6) | b2_32;
        return cp, 3;
    } else if (b0 & 0xF8) == 0xF0 {
        if index + 3 >= s.count return 0, 1;
        b1 := s[index + 1];
        b2 := s[index + 2];
        b3 := s[index + 3];
        b0_32: u32 = b0 & 0x07;
        b1_32: u32 = b1 & 0x3F;
        b2_32: u32 = b2 & 0x3F;
        b3_32: u32 = b3 & 0x3F;
        cp := (b0_32 << 18) | (b1_32 << 12) | (b2_32 << 6) | b3_32;
        return cp, 4;
    }
    return 0, 1;
}

is_ecma_whitespace_or_line_terminator :: (cp: u32) -> bool {
    if cp == 0x0009 || cp == 0x000A || cp == 0x000B || cp == 0x000C || cp == 0x000D || cp == 0x0020 {
        return true;
    }
    if cp == 0x00A0 || cp == 0x1680 || cp == 0x2028 || cp == 0x2029 || cp == 0x202F || cp == 0x205F || cp == 0x3000 || cp == 0xFEFF {
        return true;
    }
    if cp >= 0x2000 && cp <= 0x200A {
        return true;
    }
    return false;
}

javascript_parse_int :: (input_string: string, radix: int) -> float64 {
    index := 0;
    while index < input_string.count {
        cp, len := decode_utf8_char(input_string, index);
        if is_ecma_whitespace_or_line_terminator(cp) {
            index += len;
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