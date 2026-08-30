#scope_module

init_vm_symbol :: (vm: *Vm) {
    object, prototype := add_global_object(vm, "Symbol", symbol_constructor, *vm.symbol_prototype, length = 0.0);
    if !object return;

    add_instance_method(vm, prototype, "toString", symbol_to_string);
    add_instance_method(vm, prototype, "valueOf",  symbol_value_of);

    add_well_known_symbol(vm, object, "asyncDispose");
    add_well_known_symbol(vm, object, "asyncIterator");
    add_well_known_symbol(vm, object, "dispose");
    add_well_known_symbol(vm, object, "hasInstance");
    add_well_known_symbol(vm, object, "isConcatSpreadable");
    add_well_known_symbol(vm, object, "iterator");
    add_well_known_symbol(vm, object, "match");
    add_well_known_symbol(vm, object, "matchAll");
    add_well_known_symbol(vm, object, "replace");
    add_well_known_symbol(vm, object, "search");
    add_well_known_symbol(vm, object, "species");
    add_well_known_symbol(vm, object, "split");
    add_well_known_symbol(vm, object, "toPrimitive");
    add_well_known_symbol(vm, object, "toStringTag");
    add_static_method(vm, object, "for",    symbol_for,     length = 1.0);
    add_static_method(vm, object, "keyFor", symbol_key_for, length = 1.0);
}

#scope_file

add_well_known_symbol :: (vm: *Vm, symbol_object: *Gc_Object, name: string) {
    symbol := allocate_object(vm);
    symbol.kind = .SYMBOL;
    symbol.primitive_value = .{ type = .STRING, s = allocate_string(vm, tprint("Symbol.%", name)) };
    symbol_value := Value.{ type = .SYMBOL, object = symbol, symbol_object = symbol };
    add_static_property(vm, symbol_object, name, symbol_value);
}

symbol_for :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    key_string := "undefined";
    if arguments.count > 0 && arguments[0].type != .UNDEFINED {
        key_string = abstract_to_string(vm, arguments[0]);
        if vm.has_exception return .{};
    }

    for vm.global_symbol_registry {
        if it.key == key_string return it.symbol;
    }

    symbol_object := allocate_object(vm);
    symbol_object.kind = .SYMBOL;
    symbol_object.primitive_value = .{ type = .STRING, s = allocate_string(vm, key_string) };
    symbol_object.prototype = vm.symbol_prototype;
    symbol_value := Value.{ type = .SYMBOL, object = symbol_object, symbol_object = symbol_object };
    array_add(*vm.global_symbol_registry, .{ key = copy_string(key_string), symbol = symbol_value });
    return symbol_value;
}

symbol_key_for :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count < 1 || (arguments[0].type != .SYMBOL && (arguments[0].type != .OBJECT || !arguments[0].object || arguments[0].object.kind != .SYMBOL)) {
        throw_exception(vm, "TypeError: Symbol.keyFor requires that argument be a Symbol");
        return .{};
    }

    symbol_value := arguments[0];
    symbol_object := ifx symbol_value.type == .SYMBOL then symbol_value.symbol_object else symbol_value.object;

    for vm.global_symbol_registry {
        registry_object := ifx it.symbol.type == .SYMBOL then it.symbol.symbol_object else it.symbol.object;
        if registry_object == symbol_object {
            return .{ type = .STRING, s = allocate_string(vm, it.key) };
        }
    }

    return .{ type = .UNDEFINED };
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
