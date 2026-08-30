init_vm_function :: (vm: *Vm) {
    if !vm.function_prototype {
        vm.function_prototype = allocate_object(vm);
        vm.function_prototype.prototype = vm.object_prototype;
    }

    if !vm.async_function_prototype {
        set_object_property(vm, vm.function_prototype, "length", Value.{ type = .NUMBER, number = 0.0 });
        set_object_property(vm, vm.function_prototype, "name", Value.{ type = .STRING, s = "" });

        caller_getter_val := Value.{ type = .NATIVE_FUNCTION, native_function = function_caller_getter };
        caller_setter_val := Value.{ type = .NATIVE_FUNCTION, native_function = function_caller_setter };
        args_getter_val   := Value.{ type = .NATIVE_FUNCTION, native_function = function_arguments_getter };
        args_setter_val   := Value.{ type = .NATIVE_FUNCTION, native_function = function_arguments_setter };

        set_object_property(vm, vm.function_prototype, "caller__getter__", caller_getter_val);
        set_object_property(vm, vm.function_prototype, "caller__setter__", caller_setter_val);
        set_object_property(vm, vm.function_prototype, "arguments__getter__", args_getter_val);
        set_object_property(vm, vm.function_prototype, "arguments__setter__", args_setter_val);

        add_instance_method(vm, vm.function_prototype, "call", function_call);
        add_instance_method(vm, vm.function_prototype, "apply", function_apply);
        add_instance_method(vm, vm.function_prototype, "bind", function_bind);

        found_apply, apply_val := lookup_property(vm, vm.function_prototype, "apply");
        if found_apply && apply_val.type == .NATIVE_FUNCTION && apply_val.object {
            set_object_property(vm, apply_val.object, "length", Value.{ type = .NUMBER, number = 2.0 });
        }

        vm.async_function_prototype = allocate_object(vm);
        vm.async_function_prototype.prototype = vm.function_prototype;

        symbol_tag_val := Value.{ type = .STRING, s = "AsyncFunction" };
        set_object_property(vm, vm.async_function_prototype, "@@Symbol.toStringTag", symbol_tag_val);

        vm.generator_function_prototype = allocate_object(vm);
        vm.generator_function_prototype.prototype = vm.function_prototype;

        generator_prototype := allocate_object(vm);
        generator_prototype.prototype = vm.object_prototype;
        vm.generator_prototype = generator_prototype;
        set_object_property(vm, generator_prototype, "constructor", Value.{ type = .OBJECT, object = vm.generator_function_prototype });
        set_object_property(vm, generator_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "Generator" });
        set_object_property(vm, vm.generator_function_prototype, "prototype", Value.{ type = .OBJECT, object = generator_prototype });
        set_object_property(vm, vm.generator_function_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "GeneratorFunction" });

        vm.async_generator_function_prototype = allocate_object(vm);
        vm.async_generator_function_prototype.prototype = vm.function_prototype;

        async_generator_prototype := allocate_object(vm);
        async_generator_prototype.prototype = vm.object_prototype;
        vm.async_generator_prototype = async_generator_prototype;
        set_object_property(vm, async_generator_prototype, "constructor", Value.{ type = .OBJECT, object = vm.async_generator_function_prototype });
        set_object_property(vm, async_generator_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "AsyncGenerator" });
        set_object_property(vm, vm.async_generator_function_prototype, "prototype", Value.{ type = .OBJECT, object = async_generator_prototype });
        set_object_property(vm, vm.async_generator_function_prototype, "@@Symbol.toStringTag", Value.{ type = .STRING, s = "AsyncGeneratorFunction" });
    }

    vm.current_realm.async_function_prototype = vm.async_function_prototype;
    vm.current_realm.generator_function_prototype = vm.generator_function_prototype;
    vm.current_realm.async_generator_function_prototype = vm.async_generator_function_prototype;

    function_constructor_object, _ := add_global_object(vm, "Function", function_constructor, *vm.function_prototype, length = 1.0);
    if !function_constructor_object return;
    vm.function_constructor_object = function_constructor_object;

    async_function_constructor_object := allocate_object(vm);
    async_function_constructor_object.prototype = function_constructor_object;
    vm.async_function_constructor_object = async_function_constructor_object;

    async_func_val := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = async_function_constructor_object,
    };
    set_object_property(vm, async_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, async_function_constructor_object, "name", Value.{ type = .STRING, s = "AsyncFunction" });
    set_object_property(vm, async_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.async_function_prototype });

    set_object_property(vm, vm.async_function_prototype, "constructor", async_func_val);

    generator_function_constructor_object := allocate_object(vm);
    generator_function_constructor_object.prototype = function_constructor_object;
    vm.generator_function_constructor_object = generator_function_constructor_object;

    gen_func_val := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = generator_function_constructor_object,
    };

    set_object_property(vm, generator_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, generator_function_constructor_object, "name", Value.{ type = .STRING, s = "GeneratorFunction" });
    set_object_property(vm, generator_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.generator_function_prototype });

    set_object_property(vm, vm.generator_function_prototype, "constructor", gen_func_val);

    async_generator_function_constructor_object := allocate_object(vm);
    async_generator_function_constructor_object.prototype = function_constructor_object;
    vm.async_generator_function_constructor_object = async_generator_function_constructor_object;

    async_gen_func_val := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = async_generator_function_constructor_object,
    };

    set_object_property(vm, async_generator_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, async_generator_function_constructor_object, "name", Value.{ type = .STRING, s = "AsyncGeneratorFunction" });
    set_object_property(vm, async_generator_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.async_generator_function_prototype });

    set_object_property(vm, vm.async_generator_function_prototype, "constructor", async_gen_func_val);
}

function_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    callee_name := "";
    if vm.current_native_callee.type == .NATIVE_FUNCTION && vm.current_native_callee.object {
        found_name, name_val := lookup_property(vm, vm.current_native_callee.object, "name");
        if found_name && name_val.type == .STRING callee_name = name_val.s;
    }

    is_async_gen := (callee_name == "AsyncGeneratorFunction");
    is_async := is_async_gen || (callee_name == "AsyncFunction");
    is_gen := is_async_gen || (callee_name == "GeneratorFunction");

    body_str := "";
    params_str := "";
    defer if params_str.count > 0 free(params_str);

    param_count := 0;
    if arguments.count > 1 {
        builder: String_Builder;
        builder.allocator = temp;
        for i: 0..arguments.count - 2 {
            if i > 0 append(*builder, ", ");
            s := abstract_to_string(vm, arguments[i]);
            if vm.has_exception return .{};
            append(*builder, s);
            parts := split(s, ",");
            defer array_free(parts);
            for parts {
                trimmed := trim(it);
                if trimmed.count > 0 param_count += 1;
            }
        }
        params_str = builder_to_string(*builder);
    }

    if arguments.count > 0 {
        body_str = abstract_to_string(vm, arguments[arguments.count - 1]);
        if vm.has_exception return .{};
    }

    code_str := "";
    if is_async && is_gen {
        code_str = tprint("async function* anonymous(%) {\n%\n}", params_str, body_str);
    } else if is_async {
        code_str = tprint("async function anonymous(%) {\n%\n}", params_str, body_str);
    } else if is_gen {
        code_str = tprint("function* anonymous(%) {\n%\n}", params_str, body_str);
    } else {
        code_str = tprint("function anonymous(%) {\n%\n}", params_str, body_str);
    }

    ast: *Ast_Program;
    {
        push_allocator(temp);

        has_error, error_message, tokens := tokenize(code_str);
        if has_error {
            throw_exception(vm, tprint("SyntaxError: %", error_message));
            return .{};
        }

        ast_temp := build_ast(code_str, tokens);
        if ast_temp.has_error {
            throw_exception(vm, tprint("SyntaxError: %", ast_temp.error_message));
            return .{};
        }

        ast = ast_temp;
    }

    new_program: *Bytecode_Program;
    {
        push_allocator(context.default_allocator);
        new_program = generate_bytecode(ast);
    }

    if new_program.has_error {
        throw_exception(vm, tprint("SyntaxError: %", new_program.error_message));
        deinit(new_program);
        return .{};
    }

    const_map: [..] int;
    const_map.allocator = temp;
    for c: new_program.constants {
        array_add(*vm.program.constants, c);
        array_add(*const_map, vm.program.constants.count - 1);
    }

    global_map: [..] int;
    global_map.allocator = temp;
    for g: new_program.globals {
        found, index := get_global_index(vm, g);
        if found {
            array_add(*global_map, index);
        } else {
            array_add(*vm.program.globals, g);
            new_index := vm.program.globals.count - 1;
            array_add(*global_map, new_index);
            for r: vm.realms {
                if r.globals.count < vm.program.globals.count {
                    old_count := r.globals.count;
                    new_count := vm.program.globals.count;
                    new_globals: [] Value;
                    {
                        push_allocator(context.default_allocator);
                        new_globals = NewArray(new_count, Value);
                    }
                    if old_count > 0 memcpy(new_globals.data, r.globals.data, old_count * size_of(Value));
                    for i: old_count..new_count-1 {
                        is_declared := i < vm.program.declared_globals.count && vm.program.declared_globals[i];
                        new_globals[i] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
                    }
                    old_data := r.globals.data;
                    r.globals = new_globals;
                    if old_data free(old_data);
                }
            }
        }
    }

    property_map: [..] int;
    property_map.allocator = temp;
    for p: new_program.property_names {
        pointer := table_find_pointer(*vm.program.property_names_hash, p);
        if pointer {
            array_add(*property_map, pointer.*);
        } else {
            array_add(*vm.program.property_names, p);
            new_index := vm.program.property_names.count - 1;
            table_set(*vm.program.property_names_hash, p, new_index);
            array_add(*property_map, new_index);
        }
    }

    function_map: [..] int;
    function_map.allocator = temp;
    target_function_index := -1;
    for f, function_index: new_program.functions {
        array_add(*vm.program.functions, f);
        new_function_index := vm.program.functions.count - 1;
        array_add(*function_map, new_function_index);
        if target_function_index == -1 && !(f.flags & .TOP_LEVEL) {
            target_function_index = new_function_index;
        }
    }

    if target_function_index == -1 && function_map.count > 0 {
        target_function_index = function_map[0];
    }

    for function_index: function_map {
        f := vm.program.functions[function_index];
        for * inst: f.instructions {
            if inst.op_code == {
                case .LOAD_CONST; #through;
                case .ADD_CONST; #through;
                case .SUB_CONST;
                    if inst.imm < const_map.count inst.imm = cast(u16) const_map[inst.imm];
                case .LOAD_GLOBAL; #through;
                case .STORE_GLOBAL;
                    if inst.imm < global_map.count inst.imm = cast(u16) global_map[inst.imm];
                case .GET_FIELD; #through;
                case .SET_FIELD; #through;
                case .DELETE_PROPERTY;
                    if inst.imm < property_map.count inst.imm = cast(u16) property_map[inst.imm];
                case .LOAD_FUNC;
                    if inst.imm < function_map.count inst.imm = cast(u16) function_map[inst.imm];
            }
        }
    }

    loaded_func := vm.program.functions[target_function_index];
    function_object := allocate_object(vm);
    function_object.bytecode_function = loaded_func;
    if is_async_gen {
        target_prototype: *Gc_Object = vm.async_generator_function_prototype;
        if (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION) && this.object {
            found_prototype, prototype_value := lookup_property(vm, this.object, "prototype");
            if found_prototype && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) && prototype_value.object {
                target_prototype = prototype_value.object;
            } else {
                new_target_realm := this.object.realm;
                if new_target_realm && new_target_realm.async_generator_function_prototype {
                    target_prototype = new_target_realm.async_generator_function_prototype;
                }
            }
        }
        function_object.prototype = target_prototype;
    } else if is_async {
        target_prototype: *Gc_Object = vm.async_function_prototype;
        if (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION) && this.object {
            found_prototype, prototype_value := lookup_property(vm, this.object, "prototype");
            if found_prototype && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) && prototype_value.object {
                target_prototype = prototype_value.object;
            } else {
                new_target_realm := this.object.realm;
                if new_target_realm && new_target_realm.async_function_prototype {
                    target_prototype = new_target_realm.async_function_prototype;
                }
            }
        }
        function_object.prototype = target_prototype;
    } else if is_gen {
        target_prototype: *Gc_Object = vm.generator_function_prototype;
        if (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION) && this.object {
            found_prototype, prototype_value := lookup_property(vm, this.object, "prototype");
            if found_prototype && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) && prototype_value.object {
                target_prototype = prototype_value.object;
            } else {
                new_target_realm := this.object.realm;
                if new_target_realm && new_target_realm.generator_function_prototype {
                    target_prototype = new_target_realm.generator_function_prototype;
                }
            }
        }
        function_object.prototype = target_prototype;
    } else {
        function_object.prototype = vm.function_prototype;
    }

    if vm.current_native_callee.type == .NATIVE_FUNCTION && vm.current_native_callee.object {
        function_object.realm = vm.current_native_callee.object.realm;
    }

    result := Value.{ type = .FUNCTION };
    result.function.function = loaded_func;
    result.function.environment = null;
    result.object = function_object;

    set_object_property(vm, function_object, "length", .{ type = .NUMBER, number = cast(float64) param_count });
    set_object_property(vm, function_object, "name", .{ type = .STRING, s = "anonymous" });

    if is_async_gen {
        prototype_object := allocate_object(vm);
        found_prototype, prototype_value := lookup_property(vm, vm.async_generator_function_prototype, "prototype");
        if found_prototype && prototype_value.type == .OBJECT {
            prototype_object.prototype = prototype_value.object;
        } else {
            prototype_object.prototype = vm.object_prototype;
        }
        set_object_property(vm, function_object, "prototype", .{ type = .OBJECT, object = prototype_object });
    } else if is_gen {
        prototype_object := allocate_object(vm);
        found_prototype, prototype_value := lookup_property(vm, vm.generator_function_prototype, "prototype");
        if found_prototype && prototype_value.type == .OBJECT {
            prototype_object.prototype = prototype_value.object;
        } else {
            prototype_object.prototype = vm.object_prototype;
        }
        set_object_property(vm, function_object, "prototype", .{ type = .OBJECT, object = prototype_object });
    } else if !is_async {
        prototype_object := allocate_object(vm);
        prototype_object.prototype = vm.object_prototype;
        set_object_property(vm, function_object, "prototype", .{ type = .OBJECT, object = prototype_object });
        set_object_property(vm, prototype_object, "constructor", result);
    }

    array_free(new_program.functions);
    array_free(new_program.constants);
    array_free(new_program.globals);
    array_free(new_program.declared_globals);
    array_free(new_program.property_names);
    array_free(new_program.deferred_functions);
    deinit(*new_program.property_names_hash);
    free(new_program);

    return result;
}

empty_function :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    return .{ type = .UNDEFINED };
}

function_call :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Function.prototype.call called on non-function");
        return .{};
    }

    this_arg := Value.{};
    if arguments.count > 0 this_arg = arguments[0];

    call_args: [] Value;
    if arguments.count > 1 {
        call_args.data = arguments.data + 1;
        call_args.count = arguments.count - 1;
    }

    return call_value(vm, this_arg, this, call_args, false);
}

function_apply :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Function.prototype.apply called on non-callable");
        return .{};
    }

    this_argument := Value.{ type = .UNDEFINED };
    if arguments.count > 0 {
        this_argument = arguments[0];
    }

    arguments_array := Value.{ type = .UNDEFINED };
    if arguments.count > 1 {
        arguments_array = arguments[1];
    }

    if arguments_array.type == .UNDEFINED || arguments_array.type == .NULL {
        return call_value(vm, this_argument, this, .[]);
    }

    if arguments_array.type != .OBJECT && arguments_array.type != .ARRAY {
        throw_exception(vm, "TypeError: CreateListFromArrayLike called on non-object");
        return .{};
    }

    arguments_object := arguments_array.object;
    if !arguments_object return call_value(vm, this_argument, this, .[]);

    found_length, length_value := lookup_property(vm, arguments_object, "length");
    if vm.has_exception return .{};

    arguments_length: s64 = 0;
    if found_length {
        length_number := value_to_number(length_value);
        if vm.has_exception return .{};
        if !isnan(length_number) && length_number > 0 {
            if length_number > 9007199254740991.0 length_number = 9007199254740991.0;
            arguments_length = cast(s64) length_number;
        }
    }

    if arguments_length > 2147483647 {
        throw_exception(vm, "RangeError: Invalid array length");
        return .{};
    }

    arguments_list: [..] Value;
    arguments_list.allocator = temp;

    for i: 0..arguments_length - 1 {
        index_string := tprint("%", i);
        found_element, element_value := lookup_property(vm, arguments_object, index_string);
        if vm.has_exception return .{};

        if found_element {
            array_add(*arguments_list, element_value);
        } else {
            array_add(*arguments_list, .{ type = .UNDEFINED });
        }
    }

    return call_value(vm, this_argument, this, arguments_list);
}

function_bind :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Function.prototype.bind called on non-function");
        return .{};
    }

    bound_object := allocate_object(vm);
    bound_object.prototype = vm.function_prototype;
    if this.object && this.object.realm {
        bound_object.realm = this.object.realm;
    }

    array_add(*bound_object.fields, this);

    this_arg := Value.{};
    if arguments.count > 0 this_arg = arguments[0];
    array_add(*bound_object.fields, this_arg);

    for i: 1..arguments.count - 1 {
        array_add(*bound_object.fields, arguments[i]);
    }

    result := Value.{
        type = .NATIVE_FUNCTION,
        native_function = bound_function_runner,
        object = bound_object,
    };

    return result;
}

bound_function_runner :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    callee := vm.current_native_callee;

    if !callee.object || callee.object.fields.count < 2 {
        throw_exception(vm, "TypeError: Invalid bound function");
        return .{};
    }

    target_func := callee.object.fields[0];
    bound_this  := callee.object.fields[1];

    final_args: [..] Value;
    for i: 2..callee.object.fields.count - 1 {
        array_add(*final_args, callee.object.fields[i]);
    }
    for arguments {
        array_add(*final_args, it);
    }

    effective_this := ifx is_new then this else bound_this;

    result := call_value(vm, effective_this, target_func, final_args, is_new);

    array_free(final_args);
    return result;
}

function_caller_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    func: *Bytecode_Function = null;
    if this.type == .FUNCTION {
        func = this.function.function;
    } else if this.type == .OBJECT && this.object {
        func = this.object.bytecode_function;
    }

    if func {
        if (func.flags & .IS_STRICT) || (func.flags & .ARROW) || (func.flags & .ASYNC) || (func.flags & .GENERATOR) {
            throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
            return .{};
        }
    }

    // If func is the currently running function (top of stack)
    if func && vm.current_function == func {
        if vm.call_frames.count > 0 {
            caller_frame := *vm.call_frames[vm.call_frames.count - 1];
            if caller_frame.function {
                if (caller_frame.function.flags & .TOP_LEVEL) {
                    return .{ type = .NULL };
                }
                if (caller_frame.function.flags & .IS_STRICT) {
                    return .{ type = .NULL };
                }
                if caller_frame.callee_value.type == .FUNCTION || (caller_frame.callee_value.type == .OBJECT && caller_frame.callee_value.object != null) {
                    return caller_frame.callee_value;
                }
                return Value.{ type = .FUNCTION, function = .{ function = caller_frame.function, environment = caller_frame.environment } };
            }
        }
        return .{ type = .NULL };
    }

    if vm.call_frames.count > 0 {
        for < i: vm.call_frames.count - 1 .. 0 {
            frame := *vm.call_frames[i];
            if func == null || frame.function == func {
                if i > 0 {
                    caller_frame := *vm.call_frames[i - 1];
                    if caller_frame.function {
                        if (caller_frame.function.flags & .TOP_LEVEL) {
                            return .{ type = .NULL };
                        }
                        if (caller_frame.function.flags & .IS_STRICT) {
                            return .{ type = .NULL };
                        }
                        if caller_frame.callee_value.type == .FUNCTION || (caller_frame.callee_value.type == .OBJECT && caller_frame.callee_value.object != null) {
                            return caller_frame.callee_value;
                        }
                        return Value.{ type = .FUNCTION, function = .{ function = caller_frame.function, environment = caller_frame.environment } };
                    }
                }
                return .{ type = .NULL };
            }
        }
    }

    return .{ type = .NULL };
}

function_caller_setter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
    return .{};
}

function_arguments_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if this.type != .FUNCTION && this.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: 'arguments' accessor called on non-function");
        return .{};
    }

    if this.type == .FUNCTION && this.function.function {
        func := this.function.function;
        if (func.flags & .IS_STRICT) || (func.flags & .ARROW) || (func.flags & .ASYNC) || (func.flags & .GENERATOR) {
            throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
            return .{};
        }
        return .{ type = .NULL };
    }

    if this.type == .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
        return .{};
    }

    return .{ type = .NULL };
}

function_arguments_setter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
    return .{};
}
