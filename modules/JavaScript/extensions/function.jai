#scope_module

init_vm_function :: (vm: *Vm) {
    if !vm.function_prototype {
        vm.function_prototype = allocate_object(vm);
        vm.function_prototype.prototype = vm.object_prototype;
    }

    if !vm.async_function_prototype {
        set_object_property(vm, vm.function_prototype, "length", Value.{ type = .NUMBER, number = 0.0 });
        set_object_property(vm, vm.function_prototype, "name", Value.{ type = .STRING, s = "" });

        caller_getter_value := Value.{ type = .NATIVE_FUNCTION, native_function = function_caller_getter };
        caller_setter_value := Value.{ type = .NATIVE_FUNCTION, native_function = function_caller_setter };
        arguments_getter_value := Value.{ type = .NATIVE_FUNCTION, native_function = function_arguments_getter };
        arguments_setter_value := Value.{ type = .NATIVE_FUNCTION, native_function = function_arguments_setter };

        set_object_property(vm, vm.function_prototype, "caller__getter__", caller_getter_value);
        set_object_property(vm, vm.function_prototype, "caller__setter__", caller_setter_value);
        set_object_property(vm, vm.function_prototype, "arguments__getter__", arguments_getter_value);
        set_object_property(vm, vm.function_prototype, "arguments__setter__", arguments_setter_value);

        add_instance_method(vm, vm.function_prototype, "call", function_call);
        add_instance_method(vm, vm.function_prototype, "apply", function_apply);
        add_instance_method(vm, vm.function_prototype, "bind", function_bind);

        found_apply, apply_value := lookup_property(vm, vm.function_prototype, "apply");
        if found_apply && apply_value.type == .NATIVE_FUNCTION && apply_value.object {
            set_object_property(vm, apply_value.object, "length", Value.{ type = .NUMBER, number = 2.0 });
        }

        vm.async_function_prototype = allocate_object(vm);
        vm.async_function_prototype.prototype = vm.function_prototype;

        symbol_tag_value := Value.{ type = .STRING, s = "AsyncFunction" };
        set_object_property(vm, vm.async_function_prototype, "@@Symbol.toStringTag", symbol_tag_value);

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

    async_function_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = async_function_constructor_object,
    };
    set_object_property(vm, async_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, async_function_constructor_object, "name", Value.{ type = .STRING, s = "AsyncFunction" });
    set_object_property(vm, async_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.async_function_prototype });

    set_object_property(vm, vm.async_function_prototype, "constructor", async_function_value);

    generator_function_constructor_object := allocate_object(vm);
    generator_function_constructor_object.prototype = function_constructor_object;
    vm.generator_function_constructor_object = generator_function_constructor_object;

    generator_function_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = generator_function_constructor_object,
    };

    set_object_property(vm, generator_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, generator_function_constructor_object, "name", Value.{ type = .STRING, s = "GeneratorFunction" });
    set_object_property(vm, generator_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.generator_function_prototype });

    set_object_property(vm, vm.generator_function_prototype, "constructor", generator_function_value);

    async_generator_function_constructor_object := allocate_object(vm);
    async_generator_function_constructor_object.prototype = function_constructor_object;
    vm.async_generator_function_constructor_object = async_generator_function_constructor_object;

    async_generator_function_value := Value.{
        type = .NATIVE_FUNCTION,
        native_function = function_constructor,
        object = async_generator_function_constructor_object,
    };

    set_object_property(vm, async_generator_function_constructor_object, "length", Value.{ type = .NUMBER, number = 1 });
    set_object_property(vm, async_generator_function_constructor_object, "name", Value.{ type = .STRING, s = "AsyncGeneratorFunction" });
    set_object_property(vm, async_generator_function_constructor_object, "prototype", Value.{ type = .OBJECT, object = vm.async_generator_function_prototype });

    set_object_property(vm, vm.async_generator_function_prototype, "constructor", async_generator_function_value);
}

#scope_file

function_constructor :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    callee_name := "";
    if vm.current_native_callee.type == .NATIVE_FUNCTION && vm.current_native_callee.object {
        found_name, name_value := lookup_property(vm, vm.current_native_callee.object, "name");
        if found_name && name_value.type == .STRING callee_name = name_value.s;
    }

    is_async_gen := (callee_name == "AsyncGeneratorFunction");
    is_async := is_async_gen || (callee_name == "AsyncFunction");
    is_gen := is_async_gen || (callee_name == "GeneratorFunction");

    body_string := "";
    parameters_string := "";
    defer if parameters_string.count > 0 free(parameters_string);

    parameter_count := 0;
    if arguments.count > 1 {
        builder: String_Builder;
        builder.allocator = temp;
        for argument_index: 0..arguments.count - 2 {
            if argument_index > 0 append(*builder, ", ");
            argument_string := abstract_to_string(vm, arguments[argument_index]);
            if vm.has_exception return .{};
            append(*builder, argument_string);
            parts := split(argument_string, ",");
            defer array_free(parts);
            for parts {
                trimmed := trim(it);
                if trimmed.count > 0 parameter_count += 1;
            }
        }
        parameters_string = builder_to_string(*builder);
    }

    if arguments.count > 0 {
        body_string = abstract_to_string(vm, arguments[arguments.count - 1]);
        if vm.has_exception return .{};
    }

    code_string := "";
    if is_async && is_gen {
        code_string = tprint("async function* anonymous(%) {\n%\n}", parameters_string, body_string);
    } else if is_async {
        code_string = tprint("async function anonymous(%) {\n%\n}", parameters_string, body_string);
    } else if is_gen {
        code_string = tprint("function* anonymous(%) {\n%\n}", parameters_string, body_string);
    } else {
        code_string = tprint("function anonymous(%) {\n%\n}", parameters_string, body_string);
    }

    ast_program: *Ast_Program;
    {
        push_allocator(temp);

        has_error, error_message, tokens := tokenize(code_string);
        if has_error {
            throw_exception(vm, tprint("SyntaxError: %", error_message));
            return .{};
        }

        ast_temp := build_ast(code_string, tokens, allow_module_declarations = false);
        if ast_temp.has_error {
            throw_exception(vm, tprint("SyntaxError: %", ast_temp.error_message));
            return .{};
        }

        ast_program = ast_temp;
    }

    new_program: *Bytecode_Program;
    {
        push_allocator(context.default_allocator);
        new_program = generate_bytecode(ast_program);
    }

    if new_program.has_error {
        throw_exception(vm, tprint("SyntaxError: %", new_program.error_message));
        deinit(new_program);
        return .{};
    }

    constant_map: [..] int;
    constant_map.allocator = temp;
    for constant_value: new_program.constants {
        array_add(*vm.program.constants, constant_value);
        array_add(*constant_map, vm.program.constants.count - 1);
    }

    global_map: [..] int;
    global_map.allocator = temp;
    for global_name: new_program.globals {
        found, index := get_global_index(vm, global_name);
        if found {
            array_add(*global_map, index);
        } else {
            array_add(*vm.program.globals, copy_string(global_name,, context.default_allocator));
            array_add(*vm.program.declared_globals, false);
            new_index := vm.program.globals.count - 1;
            array_add(*global_map, new_index);
            for realm: vm.realms {
                if realm.globals.count < vm.program.globals.count {
                    old_count := realm.globals.count;
                    new_count := vm.program.globals.count;
                    new_globals: [] Value;
                    {
                        push_allocator(context.default_allocator);
                        new_globals = NewArray(new_count, Value);
                    }
                    if old_count > 0 memcpy(new_globals.data, realm.globals.data, old_count * size_of(Value));
                    for global_index: old_count..new_count-1 {
                        is_declared := global_index < vm.program.declared_globals.count && vm.program.declared_globals[global_index];
                        new_globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
                    }
                    old_data := realm.globals.data;
                    realm.globals = new_globals;
                    if old_data free(old_data);
                }
            }
        }
    }

    property_map: [..] int;
    property_map.allocator = temp;
    for property_name: new_program.property_names {
        pointer := table_find_pointer(*vm.program.property_names_hash, property_name);
        if pointer {
            array_add(*property_map, pointer.*);
        } else {
            array_add(*vm.program.property_names, property_name);
            new_index := vm.program.property_names.count - 1;
            table_set(*vm.program.property_names_hash, property_name, new_index);
            array_add(*property_map, new_index);
        }
    }

    direct_eval_map: [..] int;
    direct_eval_map.allocator = temp;
    for direct_eval_info: new_program.direct_eval_infos {
        array_add(*direct_eval_map, vm.program.direct_eval_infos.count);
        array_add(*vm.program.direct_eval_infos, direct_eval_info);
    }

    function_map: [..] int;
    function_map.allocator = temp;
    target_function_index := -1;
    for target_function, function_index: new_program.functions {
        array_add(*vm.program.functions, target_function);
        new_function_index := vm.program.functions.count - 1;
        array_add(*function_map, new_function_index);
        if target_function_index == -1 && !(target_function.flags & .TOP_LEVEL) {
            target_function_index = new_function_index;
        }
    }

    if target_function_index == -1 && function_map.count > 0 {
        target_function_index = function_map[0];
    }

    for function_index: function_map {
        function_to_patch := vm.program.functions[function_index];
        for * instruction: function_to_patch.instructions {
            if instruction.op_code == {
                case .LOAD_CONST; #through;
                case .ADD_CONST; #through;
                case .SUB_CONST;
                    if instruction.imm < constant_map.count instruction.imm = cast(u16) constant_map[instruction.imm];
                case .LOAD_GLOBAL; #through;
                case .LOAD_GLOBAL_SAFE; #through;
                case .DELETE_GLOBAL; #through;
                case .STORE_GLOBAL;
                    if instruction.imm < global_map.count instruction.imm = cast(u16) global_map[instruction.imm];
                case .GET_FIELD; #through;
                case .SET_FIELD; #through;
                case .WITH_LOAD; #through;
                case .WITH_RESOLVE; #through;
                case .WITH_STORE; #through;
                case .EVAL_SCOPE_LOAD; #through;
                case .EVAL_SCOPE_STORE; #through;
                case .EVAL_SCOPE_DEFINE; #through;
                case .EVAL_SCOPE_DELETE; #through;
                case .DELETE_PROPERTY;
                    if instruction.imm < property_map.count instruction.imm = cast(u16) property_map[instruction.imm];
                case .DIRECT_EVAL;
                    if instruction.arg2 < direct_eval_map.count instruction.arg2 = cast(u16) direct_eval_map[instruction.arg2];
                case .LOAD_FUNC;
                    if instruction.imm < function_map.count instruction.imm = cast(u16) function_map[instruction.imm];
            }
        }
    }

    loaded_function := vm.program.functions[target_function_index];
    function_object := allocate_object(vm);
    function_object.bytecode_function = loaded_function;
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
    result.function.function = loaded_function;
    result.function.environment = null;
    result.object = function_object;

    set_object_property(vm, function_object, "length", .{ type = .NUMBER, number = cast(float64) parameter_count });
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

    this_argument := Value.{};
    if arguments.count > 0 this_argument = arguments[0];

    call_arguments: [] Value;
    if arguments.count > 1 {
        call_arguments.data = arguments.data + 1;
        call_arguments.count = arguments.count - 1;
    }

    return call_value(vm, this_argument, this, call_arguments, false);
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

    for argument_index: 0..arguments_length - 1 {
        index_string := tprint("%", argument_index);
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

    bound_this_argument := Value.{};
    if arguments.count > 0 bound_this_argument = arguments[0];
    array_add(*bound_object.fields, bound_this_argument);

    for argument_index: 1..arguments.count - 1 {
        array_add(*bound_object.fields, arguments[argument_index]);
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

    target_function := callee.object.fields[0];
    bound_this  := callee.object.fields[1];

    final_arguments: [..] Value;
    for field_index: 2..callee.object.fields.count - 1 {
        array_add(*final_arguments, callee.object.fields[field_index]);
    }
    for arguments {
        array_add(*final_arguments, it);
    }

    effective_this := ifx is_new then this else bound_this;

    result := call_value(vm, effective_this, target_function, final_arguments, is_new);

    array_free(final_arguments);
    return result;
}

function_caller_getter :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    target_function: *Bytecode_Function = null;
    if this.type == .FUNCTION {
        target_function = this.function.function;
    } else if this.type == .OBJECT && this.object {
        target_function = this.object.bytecode_function;
    }

    if target_function {
        if (target_function.flags & .IS_STRICT) || (target_function.flags & .ARROW) || (target_function.flags & .ASYNC) || (target_function.flags & .GENERATOR) {
            throw_exception(vm, "TypeError: 'caller' and 'arguments' are restricted function properties and cannot be accessed in this context");
            return .{};
        }
    }

    // If target_function is the currently running function (top of stack)
    if target_function && vm.current_function == target_function {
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
        for < frame_index: vm.call_frames.count - 1 .. 0 {
            frame := *vm.call_frames[frame_index];
            if target_function == null || frame.function == target_function {
                if frame_index > 0 {
                    caller_frame := *vm.call_frames[frame_index - 1];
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
        target_function := this.function.function;
        if (target_function.flags & .IS_STRICT) || (target_function.flags & .ARROW) || (target_function.flags & .ASYNC) || (target_function.flags & .GENERATOR) {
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
