init_vm_bigint :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "BigInt", bigint_constructor, *vm.bigint_prototype, length = 1.0);
    if !object return;

    add_instance_method(vm, prototype, "toString", bigint_to_string);
    add_instance_method(vm, prototype, "valueOf",  bigint_value_of);
    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "BigInt" });
}

bigint_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: BigInt is not a constructor");
        return .{};
    }

    if arguments.count == 0 return .{ type = .BIGINT, bigint_val = 0 };

    primitive := to_primitive(vm, arguments[0], .NUMBER);
    if vm.has_exception return .{};

    if primitive.type == {
        case .NUMBER;
            if isnan(primitive.number) || isinf(primitive.number) || (cast(float64) (cast(s64) primitive.number) != primitive.number) {
                throw_exception(vm, "RangeError: The number cannot be converted to a BigInt because it is not an integer");
                return .{};
            }

            return .{ type = .BIGINT, bigint_val = cast(s64) primitive.number };

        case .BOOLEAN;
            return .{ type = .BIGINT, bigint_val = ifx primitive.boolean then 1 else 0 };

        case .BIGINT;
            return primitive;

        case .STRING;
            value, success := parse_string_to_bigint(primitive.s);
            if !success {
                throw_exception(vm, "SyntaxError: Cannot convert string to BigInt");
                return .{};
            }

            return .{ type = .BIGINT, bigint_val = value };

        case .SYMBOL;
            throw_exception(vm, "TypeError: Cannot convert a Symbol value to a BigInt");
            return .{};

        case .UNDEFINED;
            throw_exception(vm, "TypeError: Cannot convert undefined to a BigInt");
            return .{};

        case .NULL;
            throw_exception(vm, "TypeError: Cannot convert null to a BigInt");
            return .{};
    }

    return .{ type = .BIGINT, bigint_val = 0 };
}

bigint_this_value :: (vm: *Vm, this: Value) -> Value, error: bool {
    if this.type == .BIGINT return this, false;

    if this.type == .OBJECT && this.object && this.object.kind == .BIGINT_WRAPPER {
        if this.object.primitive_value.type == .BIGINT return this.object.primitive_value, false;
    }

    throw_exception(vm, "TypeError: BigInt.prototype method called on incompatible receiver");

    return .{}, true;
}

format_bigint_radix :: (vm: *Vm, n: s64, radix: int) -> string {
    if n == 0 return "0";

    digits := "0123456789abcdefghijklmnopqrstuvwxyz";
    is_negative := n < 0;

    un: u64 = cast(u64) (ifx is_negative then -n else n);

    buffer: [65] u8;

    index     := 65;
    radix_u64 := cast(u64) radix;

    while un > 0 {
        rem := un % radix_u64;
        un /= radix_u64;
        index -= 1;
        buffer[index] = digits[rem];
    }

    if is_negative {
        index -= 1;
        buffer[index] = "-";
    }

    s: string;
    s.data = buffer.data + index;
    s.count = 65 - index;

    return allocate_string(vm, s);
}

bigint_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    value, error := bigint_this_value(vm, this);
    if error return .{};

    radix := 10;

    if arguments.count > 0 && arguments[0].type != .UNDEFINED {
        radix_number := abstract_to_number(vm, arguments[0]);

        if vm.has_exception return .{};

        radix = cast(int) radix_number;

        if radix < 2 || radix > 36 {
            throw_exception(vm, "RangeError: toString() radix argument must be between 2 and 36");
            return .{};
        }
    }

    result := format_bigint_radix(vm, value.bigint_val, radix);

    return .{ type = .STRING, s = result };
}

bigint_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    value, error := bigint_this_value(vm, this);
    if error return .{};

    return value;
}

parse_string_to_bigint :: (s_input: string) -> s64, bool {
    s := trim(s_input);
    if s.count == 0 return 0, true;

    if s.count >= 2 && s[0] == "0" {
        c := s[1];
        if c == "b" || c == "B" {
            digits := s;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for i: 0..digits.count-1 {
                ch := digits[i];

                if ch < "0" || ch > "1" return 0, false;

                result = result * 2 + (cast(u64) (ch - "0"));
            }

            return cast,no_check(s64) result, true;
        } else if c == "o" || c == "O" {
            digits := s;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for i: 0..digits.count-1 {
                ch := digits[i];

                if ch < "0" || ch > "7" return 0, false;

                result = result * 8 + (cast(u64) (ch - "0"));
            }

            return cast,no_check(s64) result, true;
        } else if c == "x" || c == "X" {
            digits := s;
            digits.data  += 2;
            digits.count -= 2;

            if digits.count == 0 return 0, false;

            result: u64 = 0;

            for i: 0..digits.count-1 {
                ch := digits[i];

                digit: u64 = 255;

                if      ch >= "0" && ch <= "9" digit = cast(u64) (ch - "0");
                else if ch >= "a" && ch <= "f" digit = cast(u64) (10 + ch - "a");
                else if ch >= "A" && ch <= "F" digit = cast(u64) (10 + ch - "A");

                if digit >= 16 return 0, false;

                result = result * 16 + digit;
            }

            return cast,no_check(s64) result, true;
        }
    }

    digits := s;

    sign: s64 = 1;

    if digits[0] == "+" {
        digits.data  += 1;
        digits.count -= 1;
    } else if digits[0] == "-" {
        sign = -1;

        digits.data  += 1;
        digits.count -= 1;
    }

    if digits.count == 0 return 0, false;

    result: u64 = 0;

    for i: 0..digits.count-1 {
        ch := digits[i];

        if ch < "0" || ch > "9" return 0, false;

        result = result * 10 + (cast(u64) (ch - "0"));
    }

    final_value := (cast,no_check(s64) result) * sign;

    return final_value, true;
}
