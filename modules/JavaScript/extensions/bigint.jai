#scope_module

init_vm_bigint :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "BigInt", bigint_constructor, *vm.bigint_prototype, length = 1.0);
    if !object return;

    add_instance_method(vm, prototype, "toString", bigint_to_string);
    add_instance_method(vm, prototype, "valueOf",  bigint_value_of);
    set_object_property(vm, prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "BigInt" });
}

#scope_file

bigint_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "TypeError: BigInt is not a constructor");
        return .{};
    }

    if arguments.count == 0 return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, 0) };

    primitive := to_primitive(vm, arguments[0], .NUMBER);
    if vm.has_exception return .{};

    if primitive.type == {
        case .NUMBER;
            result_big_integer, ok := big_int_from_float64(vm, primitive.number);
            if !ok {
                throw_exception(vm, "RangeError: The number cannot be converted to a BigInt because it is not an integer");
                return .{};
            }

            return .{ type = .BIGINT, big_integer = result_big_integer };

        case .BOOLEAN;
            return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, ifx primitive.boolean then 1 else 0) };

        case .BIGINT;
            return primitive;

        case .STRING;
            is_negative, limbs, success := parse_string_to_big_int_limbs(primitive.s);
            if !success {
                throw_exception(vm, "SyntaxError: Cannot convert string to BigInt");
                return .{};
            }

            return .{ type = .BIGINT, big_integer = allocate_big_int(vm, is_negative, limbs) };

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

    return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, 0) };
}

bigint_this_value :: (vm: *Vm, this: Value) -> Value, error: bool {
    if this.type == .BIGINT return this, false;

    if this.type == .OBJECT && this.object && this.object.kind == .BIGINT_WRAPPER {
        if this.object.primitive_value.type == .BIGINT return this.object.primitive_value, false;
    }

    throw_exception(vm, "TypeError: BigInt.prototype method called on incompatible receiver");

    return .{}, true;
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

    result := allocate_string(vm, format_big_int_to_string(value.big_integer, radix));

    return .{ type = .STRING, s = result };
}

bigint_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    value, error := bigint_this_value(vm, this);
    if error return .{};

    return value;
}
