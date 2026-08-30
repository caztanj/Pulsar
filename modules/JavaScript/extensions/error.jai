#scope_module

init_vm_error :: (vm: *Vm) {
    error_object, error_prototype := add_global_object(vm, "Error", error_constructor_Error, *vm.error_prototype, length = 1.0);
    if !error_object return;

    add_instance_method(vm, error_prototype, "toString", error_to_string);
    set_object_property(vm, error_prototype, "name", Value.{ type = .STRING, s = "Error" });
    set_object_property(vm, error_prototype, "message", Value.{ type = .STRING, s = "" });

    Sub_Error_Config :: struct {
        name: string;
        native_function: Native_Function;
        length: float64;
    }

    sub_errors := Sub_Error_Config.[
        .{ "TypeError",      error_constructor_TypeError,      1.0 },
        .{ "ReferenceError", error_constructor_ReferenceError, 1.0 },
        .{ "SyntaxError",    error_constructor_SyntaxError,    1.0 },
        .{ "RangeError",     error_constructor_RangeError,     1.0 },
        .{ "URIError",       error_constructor_URIError,       1.0 },
        .{ "EvalError",      error_constructor_EvalError,      1.0 },
        .{ "AggregateError", error_constructor_AggregateError, 2.0 },
    ];

    for sub_errors {
        object, prototype := add_global_object(vm, it.name, it.native_function, length = it.length, prototype_parent = vm.error_prototype);
        if !object continue;

        object.prototype = error_object;
        set_object_property(vm, prototype, "name", Value.{ type = .STRING, s = it.name });
        set_object_property(vm, prototype, "message", Value.{ type = .STRING, s = "" });
    }
}

#scope_file

error_constructor_Error          :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "Error"); }

error_constructor_TypeError      :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "TypeError"); }

error_constructor_ReferenceError :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "ReferenceError"); }

error_constructor_SyntaxError    :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "SyntaxError"); }

error_constructor_RangeError     :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "RangeError"); }

error_constructor_URIError       :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "URIError"); }

error_constructor_EvalError      :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value { return error_constructor(vm, this, arguments, is_new, "EvalError"); }

install_error_cause :: (vm: *Vm, object: *Gc_Object, options: Value) {
    if options.type != .OBJECT && options.type != .ARRAY && options.type != .FUNCTION && options.type != .NATIVE_FUNCTION return;

    if !options.object return;

    options_object := options.object;

    if !has_property(vm, options_object, "cause") return;

    if vm.has_exception return;

    found_cause, cause_value := lookup_property(vm, options_object, "cause");
    if vm.has_exception return;

    if found_cause {
        set_object_property(vm, object, "cause", cause_value);
        set_object_property(vm, object, "attr_enumerable_cause", Value.{ type = .BOOLEAN, boolean = false });
    }
}

error_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool, name: string) -> Value {
    object := allocate_object(vm);
    object.kind = .ERROR;

    found_property, index := get_global_index(vm, name);
    if found_property {
        found_prototype, prototype_value := lookup_property(vm, vm.current_realm.globals[index].object, "prototype");

        if prototype_value.type == .OBJECT object.prototype = prototype_value.object;
        else                               object.prototype = vm.error_prototype;
    } else {
        object.prototype = vm.error_prototype;
    }

    if arguments.count > 0 && arguments[0].type != .UNDEFINED {
        value := error_to_string_js_local(vm, arguments[0]);

        if vm.has_exception return .{};

        if value.type == .SYMBOL {
            throw_exception(vm, "TypeError: Cannot convert a Symbol value to a string");
            return .{};
        }

        message := value_to_string(vm, value);

        if vm.has_exception return .{};

        set_object_property(vm, object, "message", Value.{ type = .STRING, s = message });
    }

    if arguments.count > 1 {
        install_error_cause(vm, object, arguments[1]);

        if vm.has_exception return .{};
    }

    stack_trace := get_stack_trace_string(vm);
    set_object_property(vm, object, "stack", Value.{ type = .STRING, s = stack_trace });

    return .{ type = .OBJECT, object = object };
}

error_to_string :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .OBJECT return .{ type = .STRING, s = "Error" };

    found_name, name_value := lookup_property(vm, this.object, "name");
    found_message, message_value := lookup_property(vm, this.object, "message");

    name    := ifx name_value.type == .STRING then name_value.s else "Error";
    message := ifx message_value.type == .STRING then message_value.s else "";

    if message.count > 0 return .{ type = .STRING, s = allocate_string(vm, tprint("%: %", name, message)) };

    return .{ type = .STRING, s = name };
}

error_constructor_AggregateError :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return aggregate_error_constructor(vm, this, arguments, is_new);
}

aggregate_error_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    object := allocate_object(vm);
    object.kind = .ERROR;

    has_custom_prototype := false;

    if is_new && (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION || (this.type == .OBJECT && this.object.kind == .PROXY)) {
        found_prototype, prototype_value := lookup_property(vm, this.object, "prototype");

        if found_prototype && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) {
            object.prototype = prototype_value.object;
            has_custom_prototype = true;
        }
    }

    if !has_custom_prototype {
        realm := vm.current_realm;

        if is_new && (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION) {
            if this.object && this.object.realm realm = this.object.realm;
        }

        found_property, index := get_global_index(vm, "AggregateError");

        if found_property {
            found_prototype, prototype_value := lookup_property(vm, realm.globals[index].object, "prototype");
            if prototype_value.type == .OBJECT || prototype_value.type == .ARRAY {
                object.prototype = prototype_value.object;
            } else {
                object.prototype = vm.error_prototype;
            }
        } else {
            object.prototype = vm.error_prototype;
        }
    }

    if arguments.count > 1 && arguments[1].type != .UNDEFINED {
        value := error_to_string_js_local(vm, arguments[1]);

        if vm.has_exception return .{};

        if value.type == .SYMBOL {
            throw_exception(vm, "TypeError: Cannot convert a Symbol value to a string");
            return .{};
        }

        message := value_to_string(vm, value);

        if vm.has_exception return .{};

        set_object_property(vm, object, "message", Value.{ type = .STRING, s = message });
    }

    if arguments.count > 2 {
        install_error_cause(vm, object, arguments[2]);

        if vm.has_exception return .{};
    }

    errors_argument := Value.{ type = .UNDEFINED };

    if arguments.count > 0 {
        errors_argument = arguments[0];
    }

    list, success := iterable_to_list(vm, errors_argument);
    defer array_free(list);
    if !success return .{};

    errors_array := allocate_object(vm);
    errors_array.kind = .ARRAY;

    for list array_add(*errors_array.elements, it);

    set_object_property(vm, object, "errors", .{ type = .ARRAY, object = errors_array });

    stack_trace := get_stack_trace_string(vm);
    set_object_property(vm, object, "stack", Value.{ type = .STRING, s = stack_trace });

    return .{ type = .OBJECT, object = object };
}

iterable_to_list :: (vm: *Vm, iterable: Value) -> [..] Value, bool {
    result: [..] Value;

    if iterable.type == .UNDEFINED || iterable.type == .NULL {
        throw_exception(vm, "TypeError: iterable is not an object");
        return result, false;
    }

    object: *Gc_Object;

    if iterable.type == .OBJECT || iterable.type == .ARRAY || iterable.type == .FUNCTION || iterable.type == .NATIVE_FUNCTION || iterable.type == .SYMBOL {
        object = iterable.object;
    } else if iterable.type == .GENERATOR {
        object = iterable.generator_object;
    } else if iterable.type == .STRING {
        object = vm.string_prototype;
    } else if iterable.type == .NUMBER {
        object = vm.number_prototype;
    } else if iterable.type == .BOOLEAN {
        object = vm.boolean_prototype;
    } else {
        throw_exception(vm, "TypeError: iterable is not an object");
        return result, false;
    }

    iterator_symbol_name := "@@Symbol.iterator";
    found_method, method := lookup_property(vm, object, iterator_symbol_name);

    if vm.has_exception return result, false;

    if !found_method || method.type == .UNDEFINED || method.type == .NULL {
        if iterable.type == .ARRAY && object && object.kind == .ARRAY {
            for object.elements array_add(*result, it);

            return result, true;
        }
        if iterable.type == .STRING {
            for character_index: 0..iterable.s.count - 1 {
                character := slice(iterable.s, character_index, 1);
                array_add(*result, .{ type = .STRING, s = allocate_string(vm, character) });
            }

            return result, true;
        }

        throw_exception(vm, "TypeError: object is not iterable");
        return result, false;
    }

    iterator := call_value(vm, iterable, method, .[]);

    if vm.has_exception return result, false;

    if iterator.type != .OBJECT {
        throw_exception(vm, "TypeError: iterator is not an object");
        return result, false;
    }

    while true {
        found_next, next_method := lookup_property(vm, iterator.object, "next");
        if vm.has_exception return result, false;

        if !found_next || (next_method.type != .FUNCTION && next_method.type != .NATIVE_FUNCTION) {
            throw_exception(vm, "TypeError: iterator next is not callable");
            return result, false;
        }

        next_result := call_value(vm, iterator, next_method, .[]);

        if vm.has_exception return result, false;

        if next_result.type != .OBJECT {
            throw_exception(vm, "TypeError: iterator next() returned a non-object");
            return result, false;
        }

        found_done, done_value := lookup_property(vm, next_result.object, "done");

        if vm.has_exception return result, false;

        if found_done && is_truthy(done_value) break;

        found_value, value := lookup_property(vm, next_result.object, "value");

        if vm.has_exception return result, false;

        array_add(*result, value);
    }

    return result, true;
}

error_to_string_js_local :: (vm: *Vm, input: Value) -> Value {
    if input.type != .OBJECT && input.type != .ARRAY && input.type != .FUNCTION && input.type != .NATIVE_FUNCTION return input;

    found_symbol, symbol_index := get_global_index(vm, "Symbol");

    if found_symbol {
        found_to_primitive, to_primitive_symbol_value := lookup_property(vm, vm.current_realm.globals[symbol_index].object, "toPrimitive");
        if found_to_primitive && to_primitive_symbol_value.type == .SYMBOL {
            symbol_key := get_symbol_string_key(*to_primitive_symbol_value);

            found_method, method_value := lookup_property(vm, input.object, symbol_key);

            if found_method && (method_value.type == .FUNCTION || method_value.type == .NATIVE_FUNCTION) {
                hint := Value.{ type = .STRING, s = "string" };
                result := call_value(vm, input, method_value, .[hint]);
                return result;
            } else if found_method && method_value.type != .UNDEFINED && method_value.type != .NULL {
                throw_exception(vm, "TypeError: Symbol.toPrimitive is not a function");
                return .{};
            }
        }
    }

    found_to_string, to_string_value := lookup_property(vm, input.object, "toString");

    if found_to_string && (to_string_value.type == .FUNCTION || to_string_value.type == .NATIVE_FUNCTION) {
        result := call_value(vm, input, to_string_value, .[]);

        if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
    }

    found_value_of, value_of_value := lookup_property(vm, input.object, "valueOf");

    if found_value_of && (value_of_value.type == .FUNCTION || value_of_value.type == .NATIVE_FUNCTION) {
        result := call_value(vm, input, value_of_value, .[]);

        if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION return result;
    }

    throw_exception(vm, "TypeError: Cannot convert object to primitive value");

    return .{};
}
