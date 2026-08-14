init_vm_symbol :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Symbol", symbol_constructor, *vm.symbol_prototype, length = 0.0);
    if !object return;

    add_instance_method(vm, prototype, "toString", symbol_to_string);
    add_instance_method(vm, prototype, "valueOf",  symbol_value_of);

    iterator_symbol := allocate_object(vm);
    iterator_symbol.kind = .SYMBOL;
    iterator_symbol.primitive_value = .{ type = .STRING, s = "Symbol.iterator" };
    iterator_symbol_value := Value.{ type = .SYMBOL, object = iterator_symbol, symbol_object = iterator_symbol };
    add_static_property(vm, object, "iterator", iterator_symbol_value);

    to_primitive_symbol := allocate_object(vm);
    to_primitive_symbol.kind = .SYMBOL;
    to_primitive_symbol.primitive_value = .{ type = .STRING, s = "Symbol.toPrimitive" };
    to_primitive_symbol_value := Value.{ type = .SYMBOL, object = to_primitive_symbol, symbol_object = to_primitive_symbol };
    add_static_property(vm, object, "toPrimitive", to_primitive_symbol_value);

    to_string_tag_symbol := allocate_object(vm);
    to_string_tag_symbol.kind = .SYMBOL;
    to_string_tag_symbol.primitive_value = .{ type = .STRING, s = "Symbol.toStringTag" };
    to_string_tag_symbol_value := Value.{ type = .SYMBOL, object = to_string_tag_symbol, symbol_object = to_string_tag_symbol };
    add_static_property(vm, object, "toStringTag", to_string_tag_symbol_value);
}

symbol_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if is_new {
        throw_exception(vm, "Symbol is not a constructor");
        return .{};
    }

    description_value: Value = .{ type = .UNDEFINED };
    if arguments.count > 0 && arguments[0].type != .UNDEFINED {
        description_value = .{ type = .STRING, s = value_to_string(vm, arguments[0]) };
    }

    object                 := allocate_object(vm);
    object.kind             = .SYMBOL;
    object.primitive_value  = description_value;
    object.prototype        = vm.symbol_prototype;

    return .{ type = .SYMBOL, object = object, symbol_object = object };
}

symbol_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .SYMBOL {
        if this.symbol_object.primitive_value.type == .STRING {
            return .{ type = .STRING, s = tprint("Symbol(%)", this.symbol_object.primitive_value.s) };
        } else {
            return .{ type = .STRING, s = "Symbol()" };
        }
    } else if this.type == .OBJECT && this.object.kind == .SYMBOL {
        if this.object.primitive_value.type == .STRING {
            return .{ type = .STRING, s = tprint("Symbol(%)", this.object.primitive_value.s) };
        } else {
            return .{ type = .STRING, s = "Symbol()" };
        }
    }

    throw_exception(vm, "Symbol.prototype.toString requires that 'this' be a Symbol");
    return .{};
}

symbol_value_of :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type == .SYMBOL return this;
    if this.type == .OBJECT && this.object.kind == .SYMBOL {
        return .{ type = .SYMBOL, object = this.object, symbol_object = this.object };
    }

    throw_exception(vm, "Symbol.prototype.valueOf requires that 'this' be a Symbol");
    return .{};
}
