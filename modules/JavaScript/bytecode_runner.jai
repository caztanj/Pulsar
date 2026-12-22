run_bytecode :: (program: *Bytecode_Program, profile := false, permissions: Permission = 0, execute_main_function := true) -> *Vm {
    vm := New(Vm);

    vm.program     = program;
    vm.profile     = profile;
    vm.permissions = permissions;

    if profile vm.profiler = New(Profiler);

    vm.try_context_stack.allocator = temp;

    init_gc(*vm.gc);

    vm.current_realm         = New(Realm);
    vm.current_realm.globals = NewArray(program.globals.count, Value);
    for global_index: 0..vm.current_realm.globals.count-1 {
        is_declared := global_index < program.declared_globals.count && program.declared_globals[global_index];
        vm.current_realm.globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
    }

    array_add(*vm.realms, vm.current_realm);

    vm.root_shape = New(Shape);

    array_add(*vm.shapes, vm.root_shape);

    init_common_vm_globals(vm);

    if execute_main_function {
        execute_main(vm, program);
    }

    return vm;
}

execute_main :: (vm: *Vm, program: *Bytecode_Program) -> Value {
    old_program := vm.program;
    vm.program   = program;

    defer vm.program = old_program;

    main_function: *Bytecode_Function;
    for program.functions if it.name == "main" {
        main_function = it;
        break;
    }

    global_this: Value;

    found, index := get_global_index(vm, "globalThis");
    if found {
        global_this = vm.current_realm.globals[index];
    } else {
        for vm.program.globals {
            if it == "globalThis" {
                global_this = vm.current_realm.globals[it_index];
                break;
            }
        }
    }

    result: Value;
    if main_function {
        if main_function.flags & .ASYNC {
            promise_value := promise_constructor(vm, .{}, .[], true);

            async_object                := allocate_object(vm);
            async_object.kind            = .ASYNC_EXECUTION;
            async_object.generator_function  = main_function;
            async_object.generator_pc    = 0;
            async_object.async_promise   = promise_value;

            for index: 0..main_function.locals_count - 1 array_add(*async_object.generator_registers, .{ type = .UNDEFINED });

            result = promise_value;

            execute_function(vm, main_function, this_value = global_this, generator = async_object);
        } else {
            result = execute_function(vm, main_function, this_value = global_this);
        }
    }
    if vm.current_realm.globals.count < program.globals.count {
        old_globals := vm.current_realm.globals;

        vm.current_realm.globals = NewArray(program.globals.count, Value);

        for index: 0..old_globals.count-1 vm.current_realm.globals[index] = old_globals[index];
        for global_index: old_globals.count..program.globals.count-1 {
            is_declared := global_index < program.declared_globals.count && program.declared_globals[global_index];
            vm.current_realm.globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
        }

        if old_globals.data free(old_globals.data);
    }

    init(*vm.external_events_mutex);
    init(*vm.event_loop_semaphore);

    if vm.has_exception return result;

    run_event_loop(vm);

    return result;
}

execute_function :: (vm: *Vm, function: *Bytecode_Function, call_final_arguments: [] Value = .[], this_value: Value = .{}, generator: *Gc_Object = null, parent_environment: *Environment = null, callee_value: Value = .{}, inherited_with_count: int = 0, new_target: Value = .{ type = .UNDEFINED }) -> Value {
    if vm.call_stack.count >= 1000 {
        throw_exception(vm, "RangeError: Maximum call stack size exceeded");
        return .{};
    }
    if vm.profile {
        return execute_function_internal(vm, function, call_final_arguments, this_value, generator, parent_environment, callee_value, inherited_with_count, new_target, true);
    } else {
        return execute_function_internal(vm, function, call_final_arguments, this_value, generator, parent_environment, callee_value, inherited_with_count, new_target, false);
    }
}

run_microtasks :: (vm: *Vm) {
    while vm.microtask_queue.count > 0 {
        task := vm.microtask_queue[0];

        array_ordered_remove_by_index(*vm.microtask_queue, 0);

        final_arguments: [1] Value;
        final_arguments[0] = task.argument;

        call_value(vm, .{}, task.callback, final_arguments);
    }
}

run_event_loop :: (vm: *Vm) {
    while vm.timer_queue.count > 0 || vm.microtask_queue.count > 0 || vm.active_background_tasks > 0 {
        if vm.microtask_queue.count > 0 {
            run_microtasks(vm);
            continue;
        }

        lock(*vm.external_events_mutex);

        events_to_process: [..] External_Event;
        events_to_process.allocator = temp;

        for vm.external_events array_add(*events_to_process, it);

        vm.external_events.count = 0;

        unlock(*vm.external_events_mutex);

        did_external := events_to_process.count > 0;

        for event: events_to_process {
            event.handler(vm, event.data);
        }

        if did_external continue;

        now              := seconds_since_init();
        next_timer_index := -1;
        next_timer_time  := 100000000.0;

        for vm.timer_queue {
            if it.trigger_time < next_timer_time {
                next_timer_time = it.trigger_time;
                next_timer_index = it_index;
            }
        }

        if next_timer_index != -1 {
            if next_timer_time > now {
                sleep_time := cast(s32) ((next_timer_time - now) * 1000);
                wait_for(*vm.event_loop_semaphore, sleep_time);
                now = seconds_since_init();
            }

            if next_timer_time <= now {
                timer := vm.timer_queue[next_timer_index];

                if !timer.is_interval {
                    array_free(timer.arguments);
                    array_unordered_remove_by_index(*vm.timer_queue, next_timer_index);
                } else {
                    vm.timer_queue[next_timer_index].trigger_time = now + timer.interval_ms / 1000.0;
                }

                call_value(vm, .{}, timer.callback, timer.arguments);
            }
        } else if vm.active_background_tasks > 0 {
            wait_for(*vm.event_loop_semaphore, -1);
        }

        reset_temporary_storage();
    }
}

call_value :: (vm: *Vm, this: Value, callee: Value, arguments: [] Value, is_new: bool = false) -> Value {
    arguments_copy: [256] Value;

    count := min(arguments.count, 256);

    for index: 0..count - 1 arguments_copy[index] = arguments[index];

    final_arguments: [] Value;
    final_arguments.data  = arguments_copy.data;
    final_arguments.count = count;

    if callee.type == .FUNCTION {
        callee_realm := ifx callee.object && callee.object.realm then callee.object.realm else vm.current_realm;
        old_realm := vm.current_realm;
        vm.current_realm = callee_realm;
        defer vm.current_realm = old_realm;

        if is_new {
            flags := callee.function.function.flags;
            if (flags & .ASYNC) || (flags & .ARROW) || (flags & .GENERATOR) {
                throw_exception(vm, "TypeError: Function is not a constructor");
                return .{};
            }
        }

        if (callee.function.function.flags & .GENERATOR) {
            generator_object                := allocate_object(vm);
            if callee.object && callee.object.realm generator_object.realm = callee.object.realm;

            if callee.object {
                found_proto, proto_val := lookup_property(vm, callee.object, "prototype");
                if found_proto && (proto_val.type == .OBJECT || proto_val.type == .ARRAY) && proto_val.object {
                    generator_object.prototype = proto_val.object;
                }
            }
            if !generator_object.prototype {
                is_async := (callee.function.function.flags & .ASYNC) != 0;
                generator_object.prototype = ifx is_async then vm.async_generator_prototype else vm.generator_prototype;
            }

            generator_object.kind            = .GENERATOR;
            generator_object.generator_function  = callee.function.function;
            generator_object.generator_pc    = 0;
            generator_object.generator_this  = this;

            for index: 0..callee.function.function.locals_count - 1 array_add(*generator_object.generator_registers, .{ type = .UNDEFINED });

            for index: 0..final_arguments.count - 1 {
                if index < generator_object.generator_registers.count generator_object.generator_registers[index] = final_arguments[index];
                array_add(*generator_object.generator_arguments, final_arguments[index]);
            }

            if (callee.function.function.flags & .REST_PARAMETER) {
                rest_array      := allocate_object(vm);
                rest_array.kind  = .ARRAY;
                if !rest_array.prototype rest_array.prototype = vm.array_prototype;

                number_of_args := callee.function.function.arguments_count - 1;
                for index: number_of_args..final_arguments.count-1 {
                    array_add(*rest_array.elements, final_arguments[index]);
                    write_barrier(vm, rest_array, final_arguments[index]);
                }
                if number_of_args < generator_object.generator_registers.count {
                    generator_object.generator_registers[number_of_args] = .{ type = .ARRAY, object = rest_array };
                }
            }

            next_value := Value.{
                type            = .NATIVE_FUNCTION,
                native_function = generator_next,
            };

            set_object_property(vm, generator_object, "next", next_value);

            if (callee.function.function.flags & .HAS_GENERATOR_PARAM_INIT) != 0 {
                execute_function(vm, callee.function.function, .[], .{}, generator_object, callee.function.environment, callee);
                if vm.has_exception return .{};
            }

            return .{ type = .GENERATOR, generator_object = generator_object };
        }

        if (callee.function.function.flags & .ASYNC) {
            promise_value := allocate_promise(vm);

            async_object                := allocate_object(vm);
            if callee.object && callee.object.realm async_object.realm = callee.object.realm;
            async_object.kind            = .ASYNC_EXECUTION;
            async_object.generator_function  = callee.function.function;
            async_object.generator_pc    = 0;
            async_object.async_promise   = promise_value;
            async_object.generator_this  = this;

            for index: 0..callee.function.function.locals_count - 1 array_add(*async_object.generator_registers, .{ type = .UNDEFINED });

            for index: 0..final_arguments.count - 1 {
                if index < async_object.generator_registers.count async_object.generator_registers[index] = final_arguments[index];
                array_add(*async_object.generator_arguments, final_arguments[index]);
            }

            if (callee.function.function.flags & .REST_PARAMETER) {
                rest_array      := allocate_object(vm);
                rest_array.kind  = .ARRAY;
                if !rest_array.prototype rest_array.prototype = vm.array_prototype;

                number_of_args := callee.function.function.arguments_count - 1;
                for index: number_of_args..final_arguments.count-1 {
                    array_add(*rest_array.elements, final_arguments[index]);
                    write_barrier(vm, rest_array, final_arguments[index]);
                }
                if number_of_args < async_object.generator_registers.count {
                    async_object.generator_registers[number_of_args] = .{ type = .ARRAY, object = rest_array };
                }
            }

            execute_function(vm, callee.function.function, .[], .{}, async_object, callee.function.environment, callee);

            if vm.has_exception {
                exception := vm.exception;
                vm.has_exception = false;
                vm.has_stack_trace = false;
                vm.stack_trace = "";
                vm.exception = .{};
                promise_reject_inner(vm, promise_value, exception);
            }

            return promise_value;
        }

        effective_this := this;

        if is_new {
            object := allocate_object(vm);

            if callee.object {
                found, prototype_value := lookup_property(vm, callee.object, "prototype");

                if found && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) {
                    object.prototype = prototype_value.object;
                    write_barrier_object(vm, object, prototype_value.object);
                }

                current_prototype := object.prototype;
                typed_kind := Gc_Object_Kind.PLAIN;
                element_size := 1;
                while current_prototype {
                    if current_prototype == vm.uint8_array_prototype         { typed_kind = .UINT8_ARRAY; element_size = 1; break; }
                    if current_prototype == vm.int8_array_prototype          { typed_kind = .INT8_ARRAY; element_size = 1; break; }
                    if current_prototype == vm.uint8_clamped_array_prototype { typed_kind = .UINT8_CLAMPED_ARRAY; element_size = 1; break; }
                    if current_prototype == vm.uint16_array_prototype        { typed_kind = .UINT16_ARRAY; element_size = 2; break; }
                    if current_prototype == vm.int16_array_prototype         { typed_kind = .INT16_ARRAY; element_size = 2; break; }
                    if current_prototype == vm.uint32_array_prototype        { typed_kind = .UINT32_ARRAY; element_size = 4; break; }
                    if current_prototype == vm.int32_array_prototype         { typed_kind = .INT32_ARRAY; element_size = 4; break; }
                    if current_prototype == vm.float32_array_prototype       { typed_kind = .FLOAT32_ARRAY; element_size = 4; break; }
                    if current_prototype == vm.float64_array_prototype       { typed_kind = .FLOAT64_ARRAY; element_size = 8; break; }
                    if current_prototype == vm.bigint64_array_prototype      { typed_kind = .BIGINT64_ARRAY; element_size = 8; break; }
                    if current_prototype == vm.biguint64_array_prototype     { typed_kind = .BIGUINT64_ARRAY; element_size = 8; break; }
                    current_prototype = current_prototype.prototype;
                }

                if typed_kind != .PLAIN {
                    object.kind = typed_kind;
                    if final_arguments.count > 0 {
                        arg0 := final_arguments[0];
                        if arg0.type == .OBJECT && arg0.object && (arg0.object.kind == .ARRAY_BUFFER || arg0.object.kind == .SHARED_ARRAY_BUFFER) {
                            object.viewed_array_buffer = arg0.object;
                            if final_arguments.count > 1 && final_arguments[1].type == .NUMBER {
                                object.viewed_byte_offset = cast(int) final_arguments[1].number;
                                if object.viewed_byte_offset < 0 object.viewed_byte_offset = 0;
                            }
                            if final_arguments.count > 2 && final_arguments[2].type != .UNDEFINED {
                                object.viewed_fixed_length = cast(int) value_to_number(final_arguments[2]);
                                if object.viewed_fixed_length < 0 object.viewed_fixed_length = 0;
                            } else {
                                object.viewed_fixed_length = -1;
                            }
                        } else if arg0.type == .NUMBER {
                            length := cast(int) arg0.number;
                            if length < 0 length = 0;
                            buffer := cast(*u8) alloc(length * element_size);
                            memset(buffer, 0, length * element_size);
                            object.primitive_value = .{ type = .STRING, s = string.{ length * element_size, buffer } };
                        }
                    }
                }
            }

            effective_this.type   = .OBJECT;
            effective_this.object = object;
        } else {
            callee_func := callee.function.function;
            if !(callee_func.flags & .IS_STRICT) {
                if effective_this.type == .UNDEFINED || effective_this.type == .NULL || effective_this.type == .EMPTY {
                    found, index := get_global_index(vm, "globalThis");
                    if found && index < callee_realm.globals.count {
                        effective_this = callee_realm.globals[index];
                    }
                } else if effective_this.type == .BOOLEAN || effective_this.type == .NUMBER || effective_this.type == .STRING || effective_this.type == .BIGINT || effective_this.type == .SYMBOL {
                    effective_this = object_constructor(vm, .{}, .[effective_this], false);
                }
            }
        }

        call_new_target := ifx is_new then (ifx (this.type == .FUNCTION || this.type == .NATIVE_FUNCTION) then this else callee) else Value.{ type = .UNDEFINED };
        result := execute_function(vm, callee.function.function, final_arguments, effective_this, null, callee.function.environment, callee, 0, call_new_target);

        if is_new {
            if result.type == .OBJECT || result.type == .ARRAY || result.type == .FUNCTION || result.type == .NATIVE_FUNCTION return result;
            return effective_this;
        }

        return result;
    } else if callee.type == .NATIVE_FUNCTION {
        callee_realm := ifx callee.object && callee.object.realm then callee.object.realm else vm.current_realm;
        old_realm := vm.current_realm;
        vm.current_realm = callee_realm;
        defer vm.current_realm = old_realm;

        if is_new {
            if callee.object && (callee.object.prototype == vm.async_function_prototype || callee.object.prototype == vm.generator_function_prototype || callee.object.prototype == vm.async_generator_function_prototype) {
                throw_exception(vm, tprint("TypeError: % instances are not constructors", ifx callee.object.prototype == vm.async_generator_function_prototype then "AsyncGeneratorFunction" else ifx callee.object.prototype == vm.generator_function_prototype then "GeneratorFunction" else "AsyncFunction"));
                return .{};
            }

            if !is_constructor(vm, callee) {
                name := "function";
                if callee.object {
                    found_name, name_val := lookup_property(vm, callee.object, "name");
                    if found_name && name_val.type == .STRING then name = name_val.s;
                }
                throw_exception(vm, tprint("TypeError: % is not a constructor", name));
                return .{};
            }
        }

        effective_this := this;

        if is_new && effective_this.type == .UNDEFINED {
            object := allocate_object(vm);

            if callee.object {
                found, prototype_value := lookup_property(vm, callee.object, "prototype");

                if found && (prototype_value.type == .OBJECT || prototype_value.type == .ARRAY) {
                    object.prototype = prototype_value.object;
                    write_barrier_object(vm, object, prototype_value.object);
                }
            }

            effective_this.type   = .OBJECT;
            effective_this.object = object;
        }

        vm.current_native_callee = callee;
        result := callee.native_function(vm, effective_this, final_arguments, is_new);

        if vm.has_exception return .{};

        if is_new {
            if result.type == .OBJECT || result.type == .ARRAY || result.type == .FUNCTION || result.type == .NATIVE_FUNCTION return result;
            return effective_this;
        }

        return result;
    } else if callee.type == .OBJECT && callee.object && callee.object.kind == .PROXY {
        proxy_obj := callee.object;
        offset_h, found_h := shape_lookup_property(proxy_obj.shape, "handler", -1);
        offset_t, found_t := shape_lookup_property(proxy_obj.shape, "target", -1);
        if !found_h || !found_t || offset_h >= proxy_obj.fields.count || offset_t >= proxy_obj.fields.count {
            throw_exception(vm, "TypeError: Cannot perform call on a proxy that has been revoked");
            return .{};
        }
        handler := proxy_obj.fields[offset_h];
        target  := proxy_obj.fields[offset_t];

        if handler.type == .NULL || handler.type == .UNDEFINED {
            throw_exception(vm, "TypeError: Cannot perform call on a proxy that has been revoked");
            return .{};
        }

        if is_new {
            if !is_constructor(vm, target) {
                throw_exception(vm, "TypeError: Proxy target is not a constructor");
                return .{};
            }

            if handler.type == .OBJECT || handler.type == .ARRAY || handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
                found_trap, trap_value := lookup_property(vm, handler.object, "construct");
                if vm.has_exception return .{};

                if found_trap && (trap_value.type == .FUNCTION || trap_value.type == .NATIVE_FUNCTION || (trap_value.type == .OBJECT && trap_value.object && trap_value.object.kind == .PROXY)) {
                    arg_array := allocate_object(vm);
                    arg_array.kind = .ARRAY;
                    arg_array.prototype = vm.array_prototype;
                    for final_arguments array_add(*arg_array.elements, it);
                    set_object_property(vm, arg_array, "length", .{ type = .NUMBER, number = cast(float64) final_arguments.count });

                    new_target := ifx this.type == .OBJECT && this.object then this else callee;
                    result := call_value(vm, handler, trap_value, .[target, .{ type = .OBJECT, object = arg_array }, new_target]);
                    if vm.has_exception return .{};
                    if result.type != .OBJECT && result.type != .ARRAY && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION {
                        throw_exception(vm, "TypeError: Proxy construct trap must return an object");
                        return .{};
                    }
                    return result;
                } else if found_trap && trap_value.type != .UNDEFINED && trap_value.type != .NULL {
                    throw_exception(vm, "TypeError: Proxy construct trap is not callable");
                    return .{};
                }
            }

            return call_value(vm, this, target, final_arguments, is_new = true);
        } else {
            if handler.type == .OBJECT || handler.type == .ARRAY || handler.type == .FUNCTION || handler.type == .NATIVE_FUNCTION {
                found_trap, trap_value := lookup_property(vm, handler.object, "apply");
                if vm.has_exception return .{};

                if found_trap && (trap_value.type == .FUNCTION || trap_value.type == .NATIVE_FUNCTION || (trap_value.type == .OBJECT && trap_value.object && trap_value.object.kind == .PROXY)) {
                    arg_array := allocate_object(vm);
                    arg_array.kind = .ARRAY;
                    arg_array.prototype = vm.array_prototype;
                    for final_arguments array_add(*arg_array.elements, it);
                    set_object_property(vm, arg_array, "length", .{ type = .NUMBER, number = cast(float64) final_arguments.count });

                    this_arg := this;
                    return call_value(vm, handler, trap_value, .[target, this_arg, .{ type = .OBJECT, object = arg_array }]);
                } else if found_trap && trap_value.type != .UNDEFINED && trap_value.type != .NULL {
                    throw_exception(vm, "TypeError: Proxy apply trap is not callable");
                    return .{};
                }
            }

            return call_value(vm, this, target, final_arguments, is_new = false);
        }
    }

    throw_exception(vm, "TypeError: callee is not a function");

    return .{};
}

values_strict_equal :: (a: Value, b: Value) -> bool {
    is_object_a := a.type == .OBJECT || a.type == .ARRAY || a.type == .FUNCTION || a.type == .NATIVE_FUNCTION || a.type == .GENERATOR || a.type == .SYMBOL;
    is_object_b := b.type == .OBJECT || b.type == .ARRAY || b.type == .FUNCTION || b.type == .NATIVE_FUNCTION || b.type == .GENERATOR || b.type == .SYMBOL;

    if is_object_a && is_object_b {
        return a.object != null && a.object == b.object;
    }

    if a.type != b.type return false;

    if #complete a.type == {
        case .UNDEFINED;       return true;
        case .NULL;            return true;
        case .NUMBER;          return a.number               == b.number;
        case .BOOLEAN;         return a.boolean              == b.boolean;
        case .STRING;
            return a.s == b.s;
        case .EMPTY;           return true;

        case .OBJECT;          return false;
        case .ARRAY;           return false;
        case .FUNCTION;        return false;
        case .NATIVE_FUNCTION; return false;
        case .GENERATOR;       return false;
        case .SYMBOL;          return false;
        case .BIGINT;          return big_int_equals(a.big_integer, b.big_integer);
    }

    return false;
}

deinit :: (vm: *Vm) {
    if !vm return;

    vm.current_realm = null;

    array_free(vm.call_frames);

    array_free(vm.microtask_queue);

    for vm.timer_queue array_free(it.arguments);
    array_free(vm.timer_queue);

    array_free(vm.external_events);
    destroy(*vm.external_events_mutex);
    destroy(*vm.event_loop_semaphore);

    for * vm.builtin_prototypes it.* = null;
    for   vm.loaded_modules     free(it.path);
    array_free(vm.loaded_modules);

    vm.current_exports = null;
    vm.has_exception   = false;

    for vm.shapes {
        array_free(it.property_names);
        array_free(it.fast_offsets);

        deinit(*it.property_offsets);
        deinit(*it.transitions);

        free(it);
    }

    array_free(vm.shapes);

    free_gc_list :: (list_head: *Gc_Object) {
        current_object := list_head;

        while current_object {
            next := current_object.next;

            array_free(current_object.fields);
            array_free(current_object.elements);

            if current_object.kind == {
                case .MAP; #through;
                case .SET; #through;
                case .WEAK_MAP;
                    array_free(current_object.map_entries);
                case .PROMISE;
                    array_free(current_object.promise_then_callbacks);
                case .GENERATOR; #through;
                case .ASYNC_EXECUTION;
                    array_free(current_object.generator_registers);
                case .REGEXP;
                    #if EXTENSIONS & .REGEXP {
                        RegExp.deinit(*current_object.regexp);
                    }
                case .ARRAY_BUFFER; #through;
                case .SHARED_ARRAY_BUFFER;
                    if current_object.primitive_value.s.data free(current_object.primitive_value.s.data);
                case;
                    if is_typed_array(current_object.kind) {
                        if current_object.primitive_value.s.data && !current_object.viewed_array_buffer free(current_object.primitive_value.s.data);
                    }
            }

            free(current_object);

            current_object = next;
        }
    }

    free_gc_list(vm.gc.young_objects);
    free_gc_list(vm.gc.old_objects);

    vm.gc.young_objects = null;
    vm.gc.old_objects = null;

    array_free(vm.gc.remembered_set);

    current_pooled_object := vm.gc.object_pool;
    while current_pooled_object {
        next := current_pooled_object.next;

        array_free(current_pooled_object.fields);
        array_free(current_pooled_object.elements);

        if current_pooled_object.kind == .MAP || current_pooled_object.kind == .SET || current_pooled_object.kind == .WEAK_MAP {
            array_free(current_pooled_object.map_entries);
        } else if current_pooled_object.kind == .PROMISE {
            array_free(current_pooled_object.promise_then_callbacks);
        } else if current_pooled_object.kind == .GENERATOR || current_pooled_object.kind == .ASYNC_EXECUTION {
            array_free(current_pooled_object.generator_registers);
        }

        free(current_pooled_object);

        current_pooled_object = next;
    }

    vm.gc.object_pool = null;

    freed_environments: Table(*Environment, bool);
    defer deinit(*freed_environments);

    current_environment := vm.gc.environments;
    while current_environment {
        next := current_environment.next;

        if table_find_pointer(*freed_environments, current_environment) break;
        table_set(*freed_environments, current_environment, true);
        array_free(current_environment.values);
        free(current_environment);

        current_environment = next;
    }

    vm.gc.environments = null;

    current_pooled := vm.gc.environment_pool;
    while current_pooled {
        next := current_pooled.next;

        if table_find_pointer(*freed_environments, current_pooled) break;
        table_set(*freed_environments, current_pooled, true);
        array_free(current_pooled.values);
        free(current_pooled);

        current_pooled = next;
    }

    vm.gc.environment_pool = null;

    for vm.realms {
        if it.globals.data free(it.globals.data);

        free(it);
    }

    array_free(vm.realms);

    curr_str := vm.gc.allocated_strings;
    while curr_str {
        next := curr_str.next;
        free(curr_str);
        curr_str = next;
    }
    vm.gc.allocated_strings = null;
    vm.gc.allocated_string_count = 0;

    if vm.profiler free(vm.profiler);

    for vm.global_symbol_registry free(it.key.data);
    array_free(vm.global_symbol_registry);

    array_free(vm.try_context_stack);
    array_free(vm.call_stack);
    array_free(vm.with_objects);

    free(vm);
}

throw_exception :: (vm: *Vm, value: Value) {
    vm.exception = value;
    vm.has_exception = true;
}

throw_exception :: (vm: *Vm, message: string) {
    stack_trace := get_stack_trace_string(vm);

    proto := vm.error_prototype;
    name  := "Error";
    actual_message := message;

    if starts_with(message, "TypeError: ") {
        name = "TypeError";
        actual_message = slice(message, 11, message.count - 11);
    } else if starts_with(message, "ReferenceError: ") {
        name = "ReferenceError";
        actual_message = slice(message, 16, message.count - 16);
    } else if starts_with(message, "RangeError: ") {
        name = "RangeError";
        actual_message = slice(message, 12, message.count - 12);
    } else if starts_with(message, "SyntaxError: ") {
        name = "SyntaxError";
        actual_message = slice(message, 13, message.count - 13);
    } else if starts_with(message, "URIError: ") {
        name = "URIError";
        actual_message = slice(message, 10, message.count - 10);
    } else if starts_with(message, "EvalError: ") {
        name = "EvalError";
        actual_message = slice(message, 11, message.count - 11);
    } else if starts_with(message, "AggregateError: ") {
        name = "AggregateError";
        actual_message = slice(message, 16, message.count - 16);
    }

    found_property, index := get_global_index(vm, name);
    if found_property {
        found_prototype, prototype_value := lookup_property(vm, vm.current_realm.globals[index].object, "prototype");
        if prototype_value.type == .OBJECT proto = prototype_value.object;
    }

    error_object := allocate_object(vm);
    error_object.prototype = proto;

    set_object_property(vm, error_object, "name", Value.{ type = .STRING, s = allocate_string(vm, name) });

    message_value := Value.{ type = .STRING, s = allocate_string(vm, actual_message) };
    set_object_property(vm, error_object, "message", message_value);

    stack_value := Value.{ type = .STRING, s = stack_trace };
    set_object_property(vm, error_object, "stack", stack_value);

    vm.exception = .{ type = .OBJECT, object = error_object };
    vm.has_exception = true;
    vm.has_stack_trace = true;
    vm.stack_trace = stack_trace;
}

allocate_string :: (vm: *Vm, string_value: string) -> string {
    if !string_value || string_value.count == 0 return "";

    if vm.gc.string_threshold > 0 && vm.gc.allocated_string_count >= vm.gc.string_threshold {
        collect_garbage_major(vm);
    }

    push_allocator(context.default_allocator);

    total_size := size_of(String_Header) + string_value.count + 1;
    header := cast(*String_Header) alloc(total_size);
    header.marked   = false;
    header.magic    = 0x53545247;
    header.count    = string_value.count;
    header.next     = vm.gc.allocated_strings;
    header.previous = null;

    if vm.gc.allocated_strings vm.gc.allocated_strings.previous = header;
    vm.gc.allocated_strings = header;
    vm.gc.allocated_string_count += 1;

    data_pointer := cast(*u8)(header + 1);
    memcpy(data_pointer, string_value.data, string_value.count);
    data_pointer[string_value.count] = 0;

    #if TRACE_ALLOCATIONS {
        print("[Alloc] String (count: %, total_strings: %)\n", string_value.count, vm.gc.allocated_string_count);
    }

    return string.{ count = string_value.count, data = data_pointer };
}

allocate_string_from_builder :: (vm: *Vm, builder: *String_Builder) -> string {
    temp_str: string;
    {
        push_allocator(temp);
        temp_str = builder_to_string(builder);
    }
    return allocate_string(vm, temp_str);
}

value_to_string :: (vm: *Vm, value: Value) -> string {
    if #complete value.type == {
        case .UNDEFINED; return "undefined";
        case .NULL;      return "null";
        case .STRING;    return value.s;
        case .NUMBER;    return format_js_number(value.number);
        case .BOOLEAN;   return ifx value.boolean "true" else "false";
        case .SYMBOL;
            if value.symbol_object.primitive_value.type == .STRING {
                return tprint("Symbol(%)", value.symbol_object.primitive_value.s);
            } else {
                return "Symbol()";
            }

        case .OBJECT;
            if value.object.kind == .PROMISE         return "[object Promise]";
            if value.object.kind == .BOOLEAN_WRAPPER return ifx value.object.primitive_value.boolean "true" else "false";
            if value.object.kind == .NUMBER_WRAPPER  return value_to_string(vm, value.object.primitive_value);
            if value.object.kind == .STRING_WRAPPER  return value_to_string(vm, value.object.primitive_value);
            if value.object.kind == .BIGINT_WRAPPER  return value_to_string(vm, value.object.primitive_value);
            if value.object.kind == .GENERATOR       return "[object Generator]";

            return "[object Object]";

        case .ARRAY;           return "[object Array]";
        case .FUNCTION;        return "[object Function]";
        case .NATIVE_FUNCTION; return "[object NativeFunction]";
        case .GENERATOR;       return "[object Generator]";
        case .BIGINT;
            formatted := format_big_int_to_string(value.big_integer, 10);
            if vm return allocate_string(vm, formatted);
            return formatted;
        case .EMPTY;           return "empty";
    }
}

ToPrimitive_Hint :: enum {
    DEFAULT;
    NUMBER;
    STRING;
}

Microtask :: struct {
    callback: Value;
    argument: Value;
}

Realm :: struct {
    globals: [] Value;
    async_function_prototype: *Gc_Object;
    generator_function_prototype: *Gc_Object;
    async_generator_function_prototype: *Gc_Object;
}

Module_Entry :: struct {
    path:    string;
    exports: Value;
}

Call_Frame :: struct {
    function:             *Bytecode_Function;
    environment:          *Environment;
    registers:            [] Value;
    registers_data:       *Value;
    instructions_pointer: *Instruction;
    pc_pointer:           *Instruction;
    pc_end:               *Instruction;
    dest_register:        u16;
    initial_try_count:    s64;
    initial_with_count:   int;
    with_search_floor:    int;
    generator:            *Gc_Object;
    realm:                *Realm;
    callee_value:         Value;
}

Timer :: struct {
    timer_id: int;
    callback: Value;
    arguments: [..] Value;
    trigger_time: float64;
    is_interval: bool;
    interval_ms: float64;
}

External_Event :: struct {
    data: *void;
    handler: (vm: *Vm, data: *void);
}

String_Header :: struct {
    next:     *String_Header;
    previous: *String_Header;
    magic:    u32 = 0x53545247;
    marked:   bool;
    count:    s64;
}

Global_Symbol_Entry :: struct {
    key: string;
    symbol: Value;
}

Vm :: struct {
    gc: Gc;

    permissions: Permission;

    current_realm: *Realm;
    realms:        [..] *Realm;

    global_symbol_registry: [..] Global_Symbol_Entry;

    shapes:        [..] *Shape;
    root_shape:    *Shape;

    union {
        builtin_prototypes: [40] *Gc_Object;
        struct {
            object_prototype:  *Gc_Object;
            number_prototype:  *Gc_Object;
            array_prototype:   *Gc_Object;
            string_prototype:  *Gc_Object;
            boolean_prototype: *Gc_Object;
            date_prototype:    *Gc_Object;
            uint8_array_prototype: *Gc_Object;
            int8_array_prototype: *Gc_Object;
            uint16_array_prototype: *Gc_Object;
            int16_array_prototype: *Gc_Object;
            uint32_array_prototype: *Gc_Object;
            int32_array_prototype: *Gc_Object;
            float32_array_prototype: *Gc_Object;
            float64_array_prototype: *Gc_Object;
            uint8_clamped_array_prototype: *Gc_Object;
            bigint64_array_prototype: *Gc_Object;
            biguint64_array_prototype: *Gc_Object;
            error_prototype:   *Gc_Object;
            regexp_prototype:  *Gc_Object;
            symbol_prototype:  *Gc_Object;
            function_prototype:*Gc_Object;
            function_constructor_object: *Gc_Object;
            async_function_prototype: *Gc_Object;
            async_function_constructor_object: *Gc_Object;
            generator_function_prototype: *Gc_Object;
            generator_prototype: *Gc_Object;
            generator_function_constructor_object: *Gc_Object;
            async_generator_function_prototype: *Gc_Object;
            async_generator_prototype: *Gc_Object;
            async_generator_function_constructor_object: *Gc_Object;
            array_buffer_prototype:*Gc_Object;
            shared_array_buffer_prototype:*Gc_Object;
            data_view_prototype:   *Gc_Object;
            bigint_prototype:      *Gc_Object;
            iterator_prototype:    *Gc_Object;
            map_prototype:         *Gc_Object;
            set_prototype:         *Gc_Object;
            map_iterator_prototype:*Gc_Object;
            set_iterator_prototype:*Gc_Object;
            array_iterator_prototype:*Gc_Object;
            promise_prototype:     *Gc_Object;
        };
    };

    disposable_stack_prototype:       *Gc_Object;
    async_disposable_stack_prototype: *Gc_Object;
    finalization_registry_prototype:  *Gc_Object;
    weak_ref_prototype:               *Gc_Object;
    weak_map_prototype:               *Gc_Object;
    weak_set_prototype:               *Gc_Object;

    program:         *Bytecode_Program;

    current_native_callee: Value;
    last_looked_up_property: string;
    microtask_queue: [..] Microtask;
    timer_queue:     [..] Timer;
    timer_id_counter: int;

    active_background_tasks: int;

    external_events_mutex: Mutex;
    external_events:       [..] External_Event;

    event_loop_semaphore: Semaphore;

    exception:     Value;
    has_exception: bool;

    has_stack_trace: bool;
    stack_trace: string;

    silence_console_output: bool;


    loaded_modules:  [..] Module_Entry;
    current_exports: *Gc_Object;

    profile: bool;
    profiler: *Profiler;

    try_context_stack: [..] Try_Context;
    call_stack:        [..] *Environment;
    with_objects:      [..] *Gc_Object;
    call_frames:        [..] Call_Frame;

    current_function: *Bytecode_Function;
    current_pc:       *Instruction;
    symbol_values_by_key: Table(string, Value);
}

Profiler :: struct {
    instruction_counts: [256] int;
}

Environment :: struct {
    marked: bool;

    next:     *Environment;
    previous: *Environment;
    parent:   *Environment;

    values: [..] Value;

    this_value: Value;
    home_object: *Gc_Object;
    eval_scope: *Gc_Object;
    new_target: Value;

    is_captured: bool;
}

Try_Context :: struct {
    catch_pc:  int;
    catch_reg: u16;
    with_stack_count: int;
}

Promise_Status :: enum {
    PENDING;
    FULFILLED;
    REJECTED;
}

Shape :: struct {
    marked: bool;
    has_attributes: bool;
    has_accessors:  bool;
    property_names:   [..] string;
    property_offsets: Table(string, int);

    transitions: Table(string, *Shape);

    next_offset: int;

    fast_offsets: [..] int;
}



zero_value_for_division: float64 = 0.0;
minimum_value:           float64 = #run  1.0 / zero_value_for_division;
maximum_value:           float64 = #run -1.0 / zero_value_for_division;
positive_infinity_value         := #run  1.0 / zero_value_for_division;
negative_infinity_value         := #run -1.0 / zero_value_for_division;
not_a_number_value              := #run  0.0 / zero_value_for_division;

#scope_module

add_global_object :: (vm: *Vm, name: string, native_function: Native_Function = null, prototype_slot: **Gc_Object = null, length: float64 = 1.0, prototype_parent: *Gc_Object = null, has_prototype: bool = true, is_constructor: bool = false) -> object: *Gc_Object, prototype_object: *Gc_Object {
    found, index := get_global_index(vm, name);
    if !found return null, null;

    parent_prototype := ifx prototype_parent else vm.object_prototype;

    object := allocate_object(vm);

    if native_function {
        object.prototype = vm.function_prototype;

        vm.current_realm.globals[index].type            = .NATIVE_FUNCTION;
        vm.current_realm.globals[index].native_function = native_function;
        vm.current_realm.globals[index].object          = object;

        prototype: *Gc_Object;
        if has_prototype {
            if prototype_slot && prototype_slot.* {
                prototype = prototype_slot.*;
            } else {
                prototype           = allocate_object(vm);
                prototype.prototype = parent_prototype;
                if prototype_slot prototype_slot.* = prototype;
            }

            prototype_value := Value.{
                type   = .OBJECT,
                object = prototype,
            };

            add_static_property(vm, object,    "prototype",   prototype_value);
            add_static_property(vm, prototype, "constructor", vm.current_realm.globals[index]);
        } else if !is_constructor {
            object.is_not_constructor = true;
        }

        set_object_property(vm, object, "length", .{ type = .NUMBER, number = length });
        set_object_property(vm, object, "name",   .{ type = .STRING, s      = name });

        return object, prototype;
    } else {
        object.prototype = parent_prototype;
        object.is_not_constructor = true;

        vm.current_realm.globals[index].type   = .OBJECT;
        vm.current_realm.globals[index].object = object;

        return object, null;
    }
}

get_global_index :: (vm: *Vm, name: string) -> found: bool, index: int {
    for vm.program.globals {
        if it == name return true, it_index;
    }

    return false, 0;
}

get_or_add_global_index :: (vm: *Vm, name: string) -> int {
    found, index := get_global_index(vm, name);
    if found return index;

    {
        push_allocator(context.default_allocator);
        array_add(*vm.program.globals, copy_string(name));
        array_add(*vm.program.declared_globals, false);
        array_add(*vm.program.lexical_globals, false);
        array_add(*vm.program.script_var_globals, false);
    }
    new_index := vm.program.globals.count - 1;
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
            for index: old_count..new_count-1 {
                new_globals[index] = Value.{ type = .EMPTY };
            }
            old_data := r.globals.data;
            r.globals = new_globals;
            if old_data free(old_data);
        }
    }
    return new_index;
}

get_global_object :: (vm: *Vm) -> *Gc_Object {
    found, index := get_global_index(vm, "globalThis");
    if found && index < vm.current_realm.globals.count {
        global_value := vm.current_realm.globals[index];
        if global_value.type == .OBJECT && global_value.object {
            return global_value.object;
        }
    }
    return null;
}

global_has_own_property :: (vm: *Vm, global_object: *Gc_Object, name: string) -> bool {
    found_global, global_index := get_global_index(vm, name);
    target_realm := ifx global_object && global_object.realm then global_object.realm else vm.current_realm;
    if found_global && global_index < target_realm.globals.count && target_realm.globals[global_index].type != .EMPTY {
        return true;
    }

    if global_object && global_object.shape {
        offset_pointer := table_find_pointer(*global_object.shape.property_offsets, name);
        if offset_pointer && offset_pointer.* < global_object.fields.count && global_object.fields[offset_pointer.*].type != .EMPTY {
            return true;
        }
        if global_object.shape.has_accessors {
            getter_offset := table_find_pointer(*global_object.shape.property_offsets, tprint("%__getter__", name));
            if getter_offset && getter_offset.* < global_object.fields.count && global_object.fields[getter_offset.*].type != .EMPTY {
                return true;
            }
            setter_offset := table_find_pointer(*global_object.shape.property_offsets, tprint("%__setter__", name));
            if setter_offset && setter_offset.* < global_object.fields.count && global_object.fields[setter_offset.*].type != .EMPTY {
                return true;
            }
        }
    }

    return false;
}

global_has_lexical_declaration :: (vm: *Vm, name: string) -> bool {
    found, index := get_global_index(vm, name);
    return found && index < vm.program.lexical_globals.count && vm.program.lexical_globals[index];
}

get_global_property_attributes :: (vm: *Vm, global_object: *Gc_Object, name: string) -> writable: bool, enumerable: bool, configurable: bool {
    writable := true;
    enumerable := false;
    configurable := true;

    if name == "Infinity" || name == "NaN" || name == "undefined" {
        writable = false;
        enumerable = false;
        configurable = false;
    } else {
        found, global_index := get_global_index(vm, name);
        if found && global_index < vm.program.script_var_globals.count && vm.program.script_var_globals[global_index] {
            writable = true;
            enumerable = true;
            configurable = false;
        }
    }

    if global_object && global_object.shape && global_object.shape.has_attributes {
        found_writable, writable_value := lookup_property(vm, global_object, make_attr_name("attr_writable_", name));
        if found_writable && writable_value.type == .BOOLEAN {
            writable = writable_value.boolean;
        }
        found_enumerable, enumerable_value := lookup_property(vm, global_object, make_attr_name("attr_enumerable_", name));
        if found_enumerable && enumerable_value.type == .BOOLEAN {
            enumerable = enumerable_value.boolean;
        }
        found_configurable, configurable_value := lookup_property(vm, global_object, make_attr_name("attr_configurable_", name));
        if found_configurable && configurable_value.type == .BOOLEAN {
            configurable = configurable_value.boolean;
        }
    }

    return writable, enumerable, configurable;
}

set_global_property_attributes :: (vm: *Vm, global_object: *Gc_Object, name: string, writable: bool, enumerable: bool, configurable: bool) {
    if !global_object return;
    set_own_property(vm, global_object, make_attr_name("attr_writable_", name), Value.{ type = .BOOLEAN, boolean = writable });
    set_own_property(vm, global_object, make_attr_name("attr_enumerable_", name), Value.{ type = .BOOLEAN, boolean = enumerable });
    set_own_property(vm, global_object, make_attr_name("attr_configurable_", name), Value.{ type = .BOOLEAN, boolean = configurable });
}

clear_global_property_attributes :: (vm: *Vm, global_object: *Gc_Object, name: string) {
    if !global_object || !global_object.shape return;
    keys: [5] string = .[
        make_attr_name("attr_writable_", name),
        make_attr_name("attr_enumerable_", name),
        make_attr_name("attr_configurable_", name),
        tprint("%__getter__", name),
        tprint("%__setter__", name),
    ];
    for key: keys {
        offset_pointer := table_find_pointer(*global_object.shape.property_offsets, key);
        if offset_pointer && offset_pointer.* < global_object.fields.count {
            global_object.fields[offset_pointer.*] = .{ type = .EMPTY };
        }
    }
}

init_common_vm_globals :: (vm: *Vm) {
    if !vm.object_prototype {
        vm.object_prototype = allocate_object(vm);
        vm.object_prototype.prototype = null;
    }
    if !vm.function_prototype {
        vm.function_prototype = allocate_object(vm);
        vm.function_prototype.prototype = vm.object_prototype;
    }

    init_vm_core(vm);

    #if EXTENSIONS & .OBJECT                 init_vm_object(vm);
    #if EXTENSIONS & .FUNCTION               init_vm_function(vm);
    #if EXTENSIONS & .BOOLEAN                init_vm_boolean(vm);
    #if EXTENSIONS & .MATH                   init_vm_math(vm);
    #if EXTENSIONS & .INTL                   init_vm_intl(vm);
    #if EXTENSIONS & .NUMBER                 init_vm_number(vm);
    #if EXTENSIONS & .SYMBOL                 init_vm_symbol(vm);
    #if EXTENSIONS & .ITERATOR               init_vm_iterator(vm);
    #if EXTENSIONS & .ARRAY                  init_vm_array(vm);
    #if EXTENSIONS & .STRING                 init_vm_string(vm);
    #if EXTENSIONS & .PROMISE                init_vm_promise(vm);
    #if EXTENSIONS & .JSON                   init_vm_json(vm);
    #if EXTENSIONS & .MAP                    init_vm_map(vm);
    #if EXTENSIONS & .SET                    init_vm_set(vm);
    #if EXTENSIONS & .DATE                   init_vm_date(vm);
    #if EXTENSIONS & .FILE                   init_vm_file(vm);
    #if EXTENSIONS & .PRINT                  init_vm_print(vm);
    #if EXTENSIONS & .CONSOLE                init_vm_console(vm);
    #if EXTENSIONS & .HTTP                   init_vm_http(vm);
    #if EXTENSIONS & .ROUTER                 init_vm_router(vm);
    #if EXTENSIONS & .FETCH                  init_vm_fetch(vm);
    #if EXTENSIONS & .GLOBAL_THIS            init_vm_global_this(vm);
    #if EXTENSIONS & .TYPED_ARRAY            init_vm_typed_arrays(vm);
    #if EXTENSIONS & .TIMER                  init_vm_timer(vm);
    #if EXTENSIONS & .ERROR                  init_vm_error(vm);
    #if EXTENSIONS & .REGEXP                 init_vm_regexp(vm);
    #if EXTENSIONS & .REFLECT                init_vm_reflect(vm);
    #if EXTENSIONS & .PROXY                  init_vm_proxy(vm);
    #if EXTENSIONS & .ARRAY_BUFFER           init_vm_array_buffer(vm);
    #if EXTENSIONS & .DATA_VIEW              init_vm_data_view(vm);
    #if EXTENSIONS & .DISPOSABLE_STACK       init_vm_disposable_stack(vm);
    #if EXTENSIONS & .ATOMICS                init_vm_atomics(vm);
    #if EXTENSIONS & .BIGINT                 init_vm_bigint(vm);
    #if EXTENSIONS & .URI                    init_vm_uri(vm);
    #if EXTENSIONS & .FINALIZATION_REGISTRY  init_vm_finalization_registry(vm);
    #if EXTENSIONS & .WEAK_REF               init_vm_weak_ref(vm);
    #if EXTENSIONS & .WEAK_MAP               init_vm_weak_map(vm);
    #if EXTENSIONS & .WEAK_SET               init_vm_weak_set(vm);
    #if EXTENSIONS & .TEMPORAL               init_vm_temporal(vm);
}

init_vm_core :: (vm: *Vm) {
    found, true_index := get_global_index(vm, "true");

    if found {
        vm.current_realm.globals[true_index].type    = .BOOLEAN;
        vm.current_realm.globals[true_index].boolean = true;
    }

    false_index: int;
    found, false_index = get_global_index(vm, "false");

    if found {
        vm.current_realm.globals[false_index].type    = .BOOLEAN;
        vm.current_realm.globals[false_index].boolean = false;
    }

    undefined_index: int;
    found, undefined_index = get_global_index(vm, "undefined");

    if found {
        vm.current_realm.globals[undefined_index].type = .UNDEFINED;
    }

    null_index: int;
    found, null_index = get_global_index(vm, "null");

    if found {
        vm.current_realm.globals[null_index].type = .NULL;
    }

    realm_index: int;
    found, realm_index = get_global_index(vm, "Realm");

    if found {
        vm.current_realm.globals[realm_index].type            = .NATIVE_FUNCTION;
        vm.current_realm.globals[realm_index].native_function = realm_constructor;
    }

    eval_index: int;
    found, eval_index = get_global_index(vm, "eval");
    if found {
        eval_obj := allocate_object(vm);
        eval_obj.prototype = vm.function_prototype;
        eval_obj.is_not_constructor = true;
        set_object_property(vm, eval_obj, "name", Value.{ type = .STRING, s = "eval" });
        set_object_property(vm, eval_obj, "length", Value.{ type = .NUMBER, number = 1.0 });
        vm.current_realm.globals[eval_index] = Value.{ type = .NATIVE_FUNCTION, native_function = eval_stub, object = eval_obj };
    }
}

value_to_number :: inline (value: Value) -> float64 {
    if value.type == {
        case .NUMBER;    return value.number;
        case .BOOLEAN;   return ifx value.boolean 1.0 else 0.0;
        case .STRING;    return parse_number_literal(value.s);
        case .NULL;      return 0;
        case .UNDEFINED; return not_a_number_value;
        case .OBJECT;
            if value.object.primitive_value.type == .NUMBER return value.object.primitive_value.number;
    }

    return not_a_number_value;
}

to_primitive :: (vm: *Vm, value: Value, hint: ToPrimitive_Hint = .DEFAULT) -> Value {
    if value.type != .OBJECT && value.type != .ARRAY && value.type != .FUNCTION && value.type != .NATIVE_FUNCTION && value.type != .GENERATOR return value;

    current_obj := ifx value.type == .GENERATOR value.generator_object else value.object;
    if !current_obj return value;

    found_to_primitive, to_primitive_function := lookup_property(vm, current_obj, "@@Symbol.toPrimitive");
    if vm.has_exception return .{};
    if found_to_primitive && to_primitive_function.type != .UNDEFINED && to_primitive_function.type != .NULL {
        if to_primitive_function.type == .FUNCTION || to_primitive_function.type == .NATIVE_FUNCTION || (to_primitive_function.type == .OBJECT && to_primitive_function.object.kind == .PROXY) {
            hint_string := "default";
            if hint == .NUMBER hint_string = "number";
            else if hint == .STRING hint_string = "string";

            hint_value := Value.{ type = .STRING, s = hint_string };
            result := call_value(vm, value, to_primitive_function, .[ hint_value ]);
            if vm.has_exception return .{};
            if result.type != .OBJECT && result.type != .ARRAY && result.type != .GENERATOR && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION {
                return result;
            }
            throw_exception(vm, "TypeError: Cannot convert object to primitive value");
            return .{};
        } else {
            throw_exception(vm, "TypeError: @@Symbol.toPrimitive is not a function");
            return .{};
        }
    }

    first_method  := ifx hint == .STRING then "toString" else "valueOf";
    second_method := ifx hint == .STRING then "valueOf" else "toString";

    found1, val1 := lookup_property(vm, current_obj, first_method);
    if vm.has_exception return .{};
    if found1 && (val1.type == .FUNCTION || val1.type == .NATIVE_FUNCTION || (val1.type == .OBJECT && val1.object.kind == .PROXY)) {
        result := call_value(vm, value, val1, .[]);
        if vm.has_exception return .{};
        if result.type != .OBJECT && result.type != .ARRAY && result.type != .GENERATOR && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION {
            return result;
        }
    }

    found2, val2 := lookup_property(vm, current_obj, second_method);
    if vm.has_exception return .{};
    if found2 && (val2.type == .FUNCTION || val2.type == .NATIVE_FUNCTION || (val2.type == .OBJECT && val2.object.kind == .PROXY)) {
        result := call_value(vm, value, val2, .[]);
        if vm.has_exception return .{};
        if result.type != .OBJECT && result.type != .ARRAY && result.type != .GENERATOR && result.type != .FUNCTION && result.type != .NATIVE_FUNCTION {
            return result;
        }
    }

    throw_exception(vm, "TypeError: Cannot convert object to primitive value");
    return .{};
}

abstract_to_number :: (vm: *Vm, value: Value) -> float64 {
    if value.type == .NUMBER return value.number;
    primitive_value := to_primitive(vm, value, .NUMBER);
    if vm.has_exception return not_a_number_value;

    if primitive_value.type == .SYMBOL {
        throw_exception(vm, "TypeError: Cannot convert a Symbol value to a number");
        return not_a_number_value;
    }
    if primitive_value.type == .BIGINT {
        throw_exception(vm, "TypeError: Cannot convert a BigInt value to a number");
        return not_a_number_value;
    }

    return value_to_number(primitive_value);
}

abstract_to_string :: (vm: *Vm, value: Value) -> string {
    if value.type == .STRING return value.s;

    primitive := to_primitive(vm, value, .STRING);

    if vm.has_exception return "";
    if primitive.type == .SYMBOL {
        throw_exception(vm, "TypeError: Cannot convert a Symbol value to a string");
        return "";
    }

    return value_to_string(vm, primitive);
}

value_to_property_key :: (vm: *Vm, value: Value) -> string {
    if value.type == .STRING return value.s;
    if value.type == .SYMBOL {
        return get_symbol_string_key(*value, vm);
    }
    primitive_value := to_primitive(vm, value, .STRING);
    if vm.has_exception return "";
    if primitive_value.type == .SYMBOL {
        return get_symbol_string_key(*primitive_value, vm);
    }
    return value_to_string(vm, primitive_value);
}

format_js_number :: (number_value: float64) -> string {
    if isnan(number_value) return "NaN";
    if isinf(number_value) {
        if number_value > 0 return "Infinity";
        else return "-Infinity";
    }
    if number_value == 0 return "0";

    result_string := tprint("%", FormatFloat.{ value = number_value, mode = .SHORTEST });

    exponent_position := find_index_from_left(result_string, "e");
    if exponent_position == -1 exponent_position = find_index_from_left(result_string, "E");

    if exponent_position != -1 {
        exponent_part := slice(result_string, exponent_position + 1, result_string.count - exponent_position - 1);
        mantissa := slice(result_string, 0, exponent_position);
        sign := "+";
        if starts_with(exponent_part, "-") {
            sign = "-";
            exponent_part = slice(exponent_part, 1, exponent_part.count - 1);
        } else if starts_with(exponent_part, "+") {
            sign = "+";
            exponent_part = slice(exponent_part, 1, exponent_part.count - 1);
        }
        while exponent_part.count > 1 && exponent_part[0] == #char "0" {
            exponent_part = slice(exponent_part, 1, exponent_part.count - 1);
        }
        absolute_number := abs(number_value);
        if absolute_number >= 1.0e-6 && absolute_number < 1.0e21 {
            return tprint("%", number_value);
        }
        return tprint("%e%%", mantissa, sign, exponent_part);
    }

    return result_string;
}

values_addition :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = a.number + b.number };
    }
    primitive_a := to_primitive(vm, a, .DEFAULT);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .DEFAULT);
    if vm.has_exception return .{};

    if primitive_a.type == .STRING || primitive_b.type == .STRING {
        if primitive_a.type == .SYMBOL || primitive_b.type == .SYMBOL {
            throw_exception(vm, "TypeError: Cannot convert a Symbol value to a string");
            return .{};
        }

        if vm.gc.allocated_string_count > 10000 {
            collect_garbage_major(vm);
        }

        string_a := value_to_string(vm, primitive_a);
        string_b := value_to_string(vm, primitive_b);

        if string_a.count == 0 return .{ type = .STRING, s = string_b };
        if string_b.count == 0 return .{ type = .STRING, s = string_a };

        count := string_a.count + string_b.count;

        push_allocator(context.default_allocator);

        total_size := size_of(String_Header) + count + 1;
        header := cast(*String_Header) alloc(total_size);
        header.marked   = false;
        header.magic    = 0x53545247;
        header.count    = count;
        header.next     = vm.gc.allocated_strings;
        header.previous = null;

        if vm.gc.allocated_strings vm.gc.allocated_strings.previous = header;
        vm.gc.allocated_strings = header;
        vm.gc.allocated_string_count += 1;

        data_ptr := cast(*u8)(header + 1);
        memcpy(data_ptr, string_a.data, string_a.count);
        memcpy(data_ptr + string_a.count, string_b.data, string_b.count);
        data_ptr[count] = 0;

        return .{ type = .STRING, s = string.{ count = count, data = data_ptr } };
    }

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            return .{ type = .BIGINT, big_integer = big_int_add(vm, primitive_a.big_integer, primitive_b.big_integer) };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }

    if primitive_a.type == .SYMBOL || primitive_b.type == .SYMBOL {
        throw_exception(vm, "TypeError: Cannot convert Symbol to number");
        return .{};
    }

    number_a := value_to_number(primitive_a);
    number_b := value_to_number(primitive_b);
    return .{ type = .NUMBER, number = number_a + number_b };
}

values_subtraction :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = a.number - b.number };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT return .{ type = .BIGINT, big_integer = big_int_subtract(vm, primitive_a.big_integer, primitive_b.big_integer) };
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    return .{ type = .NUMBER, number = abstract_to_number(vm, primitive_a) - abstract_to_number(vm, primitive_b) };
}

values_multiply :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = a.number * b.number };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT return .{ type = .BIGINT, big_integer = big_int_multiply(vm, primitive_a.big_integer, primitive_b.big_integer) };
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    return .{ type = .NUMBER, number = abstract_to_number(vm, primitive_a) * abstract_to_number(vm, primitive_b) };
}

values_exponentiation :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = pow(a.number, b.number) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            result_big_integer, ok := big_int_exponentiate(vm, primitive_a.big_integer, primitive_b.big_integer);
            if !ok return .{};
            return .{ type = .BIGINT, big_integer = result_big_integer };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    return .{ type = .NUMBER, number = pow(abstract_to_number(vm, primitive_a), abstract_to_number(vm, primitive_b)) };
}

values_divide :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = a.number / b.number };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            if big_int_is_zero(primitive_b.big_integer) {
                throw_exception(vm, "RangeError: Division by zero");
                return .{};
            }
            return .{ type = .BIGINT, big_integer = big_int_divide(vm, primitive_a.big_integer, primitive_b.big_integer) };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    return .{ type = .NUMBER, number = abstract_to_number(vm, primitive_a) / abstract_to_number(vm, primitive_b) };
}

values_modulo :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = fmod_cycling(a.number, b.number) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            if big_int_is_zero(primitive_b.big_integer) {
                throw_exception(vm, "RangeError: Division by zero");
                return .{};
            }
            return .{ type = .BIGINT, big_integer = big_int_modulo(vm, primitive_a.big_integer, primitive_b.big_integer) };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    return .{ type = .NUMBER, number = fmod_cycling(abstract_to_number(vm, primitive_a), abstract_to_number(vm, primitive_b)) };
}

values_bitwise_and :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_int32(a.number) & to_int32(b.number)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT return .{ type = .BIGINT, big_integer = big_int_bitwise_and(vm, primitive_a.big_integer, primitive_b.big_integer) };
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    value_a := to_int32(abstract_to_number(vm, primitive_a));
    value_b := to_int32(abstract_to_number(vm, primitive_b));

    return .{ type = .NUMBER, number = cast(float64) (value_a & value_b) };
}

to_int32 :: (number_value: float64) -> s32 {
    if isnan(number_value) || isinf(number_value) || number_value == 0.0 return 0;
    integer_value := ifx number_value < 0 then -floor(abs(number_value)) else floor(number_value);
    modular_value := fmod_cycling(integer_value, 4294967296.0);
    if modular_value < 0 modular_value += 4294967296.0;
    unsigned_value := cast,no_check(u32) modular_value;
    return cast,no_check(s32) unsigned_value;
}

to_uint32 :: (number_value: float64) -> u32 {
    if isnan(number_value) || isinf(number_value) || number_value == 0.0 return 0;
    integer_value := ifx number_value < 0 then -floor(abs(number_value)) else floor(number_value);
    modular_value := fmod_cycling(integer_value, 4294967296.0);
    if modular_value < 0 modular_value += 4294967296.0;
    return cast,no_check(u32) modular_value;
}

values_bitwise_or :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_int32(a.number) | to_int32(b.number)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT return .{ type = .BIGINT, big_integer = big_int_bitwise_or(vm, primitive_a.big_integer, primitive_b.big_integer) };
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    value_a := to_int32(abstract_to_number(vm, primitive_a));
    value_b := to_int32(abstract_to_number(vm, primitive_b));

    return .{ type = .NUMBER, number = cast(float64) (value_a | value_b) };
}

values_bitwise_xor :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_int32(a.number) ^ to_int32(b.number)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT return .{ type = .BIGINT, big_integer = big_int_bitwise_xor(vm, primitive_a.big_integer, primitive_b.big_integer) };
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    value_a := to_int32(abstract_to_number(vm, primitive_a));
    value_b := to_int32(abstract_to_number(vm, primitive_b));

    return .{ type = .NUMBER, number = cast(float64) (value_a ^ value_b) };
}

values_left_shift :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_int32(a.number) << (to_uint32(b.number) & 0x1F)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            result_big_integer := big_int_left_shift(vm, primitive_a.big_integer, primitive_b.big_integer);
            if vm.has_exception return .{};
            return .{ type = .BIGINT, big_integer = result_big_integer };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    value_a := to_int32(abstract_to_number(vm, primitive_a));
    value_b := to_uint32(abstract_to_number(vm, primitive_b)) & 0x1F;

    return .{ type = .NUMBER, number = cast(float64) (value_a << value_b) };
}

values_right_shift :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_int32(a.number) >> (to_uint32(b.number) & 0x1F)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        if primitive_a.type == .BIGINT && primitive_b.type == .BIGINT {
            result_big_integer := big_int_right_shift(vm, primitive_a.big_integer, primitive_b.big_integer);
            if vm.has_exception return .{};
            return .{ type = .BIGINT, big_integer = result_big_integer };
        }
        throw_exception(vm, "TypeError: Cannot mix BigInt and other types, use explicit conversions");
        return .{};
    }
    value_a := to_int32(abstract_to_number(vm, primitive_a));
    value_b := to_uint32(abstract_to_number(vm, primitive_b)) & 0x1F;

    return .{ type = .NUMBER, number = cast(float64) (value_a >> value_b) };
}

values_unsigned_right_shift :: (vm: *Vm, a: Value, b: Value) -> Value {
    if a.type == .NUMBER && b.type == .NUMBER {
        return .{ type = .NUMBER, number = cast(float64) (to_uint32(a.number) >> (to_uint32(b.number) & 0x1F)) };
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return .{};
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return .{};

    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        throw_exception(vm, "TypeError: BigInt has no unsigned right shift, use >> instead");
        return .{};
    }
    value_a := to_uint32(abstract_to_number(vm, primitive_a));
    value_b := to_uint32(abstract_to_number(vm, primitive_b)) & 0x1F;

    return .{ type = .NUMBER, number = cast(float64) (value_a >> value_b) };
}

compare_strings :: (string_a: string, string_b: string) -> int {
    minimum_length := min(string_a.count, string_b.count);
    for index: 0..minimum_length-1 {
        if string_a[index] != string_b[index] return cast(int) string_a[index] - cast(int) string_b[index];
    }
    return string_a.count - string_b.count;
}

compare_big_int_primitives :: (left: Value, right: Value) -> ordering: int, is_unordered: bool {
    if left.type == .BIGINT && right.type == .BIGINT {
        return big_int_compare(left.big_integer, right.big_integer), false;
    }

    if left.type == .BIGINT {
        if right.type == .NUMBER {
            ordering, is_unordered := big_int_compare_number(left.big_integer, right.number);
            return ordering, is_unordered;
        }
        if right.type == .BOOLEAN {
            ordering, is_unordered := big_int_compare_number(left.big_integer, ifx right.boolean then 1.0 else 0.0);
            return ordering, is_unordered;
        }
        if right.type == .STRING {
            is_negative, limbs, ok := parse_string_to_big_int_limbs(right.s);
            if !ok return 0, true;
            return big_int_compare_with_limbs(left.big_integer, is_negative, limbs), false;
        }
        return 0, true;
    }

    if left.type == .NUMBER {
        ordering, is_unordered := big_int_compare_number(right.big_integer, left.number);
        return -ordering, is_unordered;
    }
    if left.type == .BOOLEAN {
        ordering, is_unordered := big_int_compare_number(right.big_integer, ifx left.boolean then 1.0 else 0.0);
        return -ordering, is_unordered;
    }
    if left.type == .STRING {
        is_negative, limbs, ok := parse_string_to_big_int_limbs(left.s);
        if !ok return 0, true;
        return -big_int_compare_with_limbs(right.big_integer, is_negative, limbs), false;
    }

    return 0, true;
}

values_less_than :: (vm: *Vm, a: Value, b: Value) -> bool {
    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) || isnan(b.number) return false;
        return a.number < b.number;
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return false;
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return false;

    if primitive_a.type == .STRING && primitive_b.type == .STRING return compare_strings(primitive_a.s, primitive_b.s) < 0;
    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        ordering, is_unordered := compare_big_int_primitives(primitive_a, primitive_b);
        return !is_unordered && ordering < 0;
    }
    na := abstract_to_number(vm, primitive_a);
    nb := abstract_to_number(vm, primitive_b);
    if isnan(na) || isnan(nb) return false;
    return na < nb;
}

values_greater_than :: (vm: *Vm, a: Value, b: Value) -> bool {
    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) || isnan(b.number) return false;
        return a.number > b.number;
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return false;
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return false;

    if primitive_a.type == .STRING && primitive_b.type == .STRING return compare_strings(primitive_a.s, primitive_b.s) > 0;
    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        ordering, is_unordered := compare_big_int_primitives(primitive_a, primitive_b);
        return !is_unordered && ordering > 0;
    }
    na := abstract_to_number(vm, primitive_a);
    nb := abstract_to_number(vm, primitive_b);
    if isnan(na) || isnan(nb) return false;
    return na > nb;
}

values_less_than_equal :: (vm: *Vm, a: Value, b: Value) -> bool {
    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) || isnan(b.number) return false;
        return a.number <= b.number;
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return false;
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return false;

    if primitive_a.type == .STRING && primitive_b.type == .STRING return compare_strings(primitive_a.s, primitive_b.s) <= 0;
    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        ordering, is_unordered := compare_big_int_primitives(primitive_a, primitive_b);
        return !is_unordered && ordering <= 0;
    }
    na := abstract_to_number(vm, primitive_a);
    nb := abstract_to_number(vm, primitive_b);
    if isnan(na) || isnan(nb) return false;
    return na <= nb;
}

values_greater_than_equal :: (vm: *Vm, a: Value, b: Value) -> bool {
    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) || isnan(b.number) return false;
        return a.number >= b.number;
    }
    primitive_a := to_primitive(vm, a, .NUMBER);
    if vm.has_exception return false;
    primitive_b := to_primitive(vm, b, .NUMBER);
    if vm.has_exception return false;

    if primitive_a.type == .STRING && primitive_b.type == .STRING return compare_strings(primitive_a.s, primitive_b.s) >= 0;
    if primitive_a.type == .BIGINT || primitive_b.type == .BIGINT {
        ordering, is_unordered := compare_big_int_primitives(primitive_a, primitive_b);
        return !is_unordered && ordering >= 0;
    }
    na := abstract_to_number(vm, primitive_a);
    nb := abstract_to_number(vm, primitive_b);
    if isnan(na) || isnan(nb) return false;
    return na >= nb;
}

values_equal :: (vm: *Vm, a: Value, b: Value) -> bool {
    if a.type == b.type return values_strict_equal(a, b);

    if (a.type == .NULL && b.type == .UNDEFINED) || (a.type == .UNDEFINED && b.type == .NULL) return true;

    is_object_a := a.type == .OBJECT || a.type == .ARRAY || a.type == .FUNCTION || a.type == .NATIVE_FUNCTION || a.type == .GENERATOR;
    is_object_b := b.type == .OBJECT || b.type == .ARRAY || b.type == .FUNCTION || b.type == .NATIVE_FUNCTION || b.type == .GENERATOR;

    if is_object_a && !is_object_b {
        primitive_a := to_primitive(vm, a, .DEFAULT);
        if vm.has_exception return false;
        return values_equal(vm, primitive_a, b);
    }

    if !is_object_a && is_object_b {
        primitive_b := to_primitive(vm, b, .DEFAULT);
        if vm.has_exception return false;
        return values_equal(vm, a, primitive_b);
    }

    if a.type == .NUMBER && b.type == .STRING return a.number == string_to_float64(b.s);
    if a.type == .STRING && b.type == .NUMBER return string_to_float64(a.s) == b.number;

    if a.type == .BOOLEAN return values_equal(vm, .{ type = .NUMBER, number = ifx a.boolean 1.0 else 0.0 }, b);
    if b.type == .BOOLEAN return values_equal(vm, a, .{ type = .NUMBER, number = ifx b.boolean 1.0 else 0.0 });

    if a.type == .BIGINT && b.type == .STRING {
        is_negative, limbs, ok := parse_string_to_big_int_limbs(b.s);
        return ok && big_int_compare_with_limbs(a.big_integer, is_negative, limbs) == 0;
    }
    if a.type == .STRING && b.type == .BIGINT {
        is_negative, limbs, ok := parse_string_to_big_int_limbs(a.s);
        return ok && big_int_compare_with_limbs(b.big_integer, is_negative, limbs) == 0;
    }

    if a.type == .BIGINT && b.type == .NUMBER {
        ordering, is_unordered := big_int_compare_number(a.big_integer, b.number);
        return !is_unordered && ordering == 0;
    }
    if a.type == .NUMBER && b.type == .BIGINT {
        ordering, is_unordered := big_int_compare_number(b.big_integer, a.number);
        return !is_unordered && ordering == 0;
    }

    return false;
}

same_value_zero :: (a: Value, b: Value) -> bool {
    if a.type == .NUMBER && b.type == .NUMBER {
        if isnan(a.number) && isnan(b.number) return true;
        return a.number == b.number;
    }
    return values_strict_equal(a, b);
}

is_truthy :: (value: Value) -> bool {
    if #complete value.type == {
        case .UNDEFINED;       return false;
        case .NULL;            return false;
        case .NUMBER;          return value.number != 0 && value.number == value.number;
        case .OBJECT;          return value.object != null;
        case .ARRAY;           return value.object != null;
        case .BOOLEAN;         return value.boolean;
        case .FUNCTION;        return true;
        case .NATIVE_FUNCTION; return true;
        case .STRING;          return value.s.count > 0;
        case .GENERATOR;       return true;
        case .SYMBOL;          return true;
        case .BIGINT;          return !big_int_is_zero(value.big_integer);
        case .EMPTY;           return false;
    }

    return false;
}

get_stack_trace_string :: (vm: *Vm) -> string {
    builder: String_Builder;
    init_string_builder(*builder);
    defer free_buffers(*builder);

    if vm.current_function {
        append_stack_frame(vm, *builder, vm.current_function, vm.current_pc);
    }

    for index: 0 .. vm.call_frames.count - 1 {
        frame_index := vm.call_frames.count - 1 - index;
        frame := vm.call_frames[index];
        append_stack_frame(vm, *builder, frame.function, frame.pc_pointer);
    }

    return allocate_string_from_builder(vm, *builder);
}

is_typed_array :: inline (kind: Gc_Object_Kind) -> bool {
    return kind == .UINT8_ARRAY || kind == .INT8_ARRAY || kind == .UINT16_ARRAY || kind == .INT16_ARRAY ||
           kind == .UINT32_ARRAY || kind == .INT32_ARRAY || kind == .FLOAT32_ARRAY || kind == .FLOAT64_ARRAY ||
           kind == .UINT8_CLAMPED_ARRAY || kind == .BIGINT64_ARRAY || kind == .BIGUINT64_ARRAY;
}

get_typed_array_buffer_data :: inline (object: *Gc_Object) -> *u8, int {
    if object.viewed_array_buffer {
        if object.viewed_array_buffer.is_detached return null, 0;

        buf_data    := object.viewed_array_buffer.primitive_value.s.data;
        buf_len     := object.viewed_array_buffer.primitive_value.s.count;
        byte_offset := object.viewed_byte_offset;

        if !buf_data || byte_offset > buf_len return null, 0;

        return buf_data + byte_offset, buf_len - byte_offset;
    }
    return object.primitive_value.s.data, object.primitive_value.s.count;
}

get_typed_array_element_size :: inline (kind: Gc_Object_Kind) -> int {
    if kind == .UINT16_ARRAY || kind == .INT16_ARRAY return 2;
    if kind == .UINT32_ARRAY || kind == .INT32_ARRAY || kind == .FLOAT32_ARRAY return 4;
    if kind == .FLOAT64_ARRAY || kind == .BIGINT64_ARRAY || kind == .BIGUINT64_ARRAY return 8;
    return 1;
}

is_typed_array_out_of_bounds :: inline (object: *Gc_Object) -> bool {
    if !object.viewed_array_buffer return false;
    if object.viewed_array_buffer.is_detached return true;

    buffer_length := object.viewed_array_buffer.primitive_value.s.count;
    byte_offset := object.viewed_byte_offset;
    if byte_offset > buffer_length return true;

    if object.viewed_fixed_length >= 0 {
        fixed_byte_length := object.viewed_fixed_length * get_typed_array_element_size(object.kind);
        if byte_offset + fixed_byte_length > buffer_length return true;
    }

    return false;
}

get_typed_array_length :: inline (object: *Gc_Object) -> int {
    element_size := get_typed_array_element_size(object.kind);

    if object.viewed_array_buffer {
        if object.viewed_array_buffer.is_detached return 0;

        buf_len     := object.viewed_array_buffer.primitive_value.s.count;
        byte_offset := object.viewed_byte_offset;

        if byte_offset > buf_len return 0;

        if object.viewed_fixed_length >= 0 {
            fixed_byte_len := object.viewed_fixed_length * element_size;
            if byte_offset + fixed_byte_len > buf_len return 0;
            return object.viewed_fixed_length;
        }

        avail_bytes := buf_len - byte_offset;
        return avail_bytes / element_size;
    }

    length := object.primitive_value.s.count;
    return length / element_size;
}

get_typed_array_value :: inline (vm: *Vm, object: *Gc_Object, index: int) -> Value {
    if object.kind == .BIGINT64_ARRAY || object.kind == .BIGUINT64_ARRAY {
        data, _ := get_typed_array_buffer_data(object);
        if !data return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, 0) };
        total_length := get_typed_array_length(object);
        if index < 0 || index >= total_length return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, 0) };
        if object.kind == .BIGINT64_ARRAY {
            return .{ type = .BIGINT, big_integer = big_int_from_s64(vm, (cast(*s64) data)[index]) };
        }
        return .{ type = .BIGINT, big_integer = big_int_from_u64(vm, (cast(*u64) data)[index]) };
    }

    return .{ type = .NUMBER, number = get_typed_array_element(object, index) };
}

set_typed_array_value :: inline (object: *Gc_Object, index: int, value: Value) {
    if object.kind == .BIGINT64_ARRAY || object.kind == .BIGUINT64_ARRAY {
        data, _ := get_typed_array_buffer_data(object);
        if !data return;
        total_length := get_typed_array_length(object);
        if index < 0 || index >= total_length return;
        if object.kind == .BIGINT64_ARRAY {
            integer_value := ifx value.type == .BIGINT then big_int_to_s64(value.big_integer) else cast,no_check(s64) value_to_number(value);
            (cast(*s64) data)[index] = integer_value;
        } else {
            unsigned_value := ifx value.type == .BIGINT then big_int_to_u64(value.big_integer) else cast,no_check(u64) cast,no_check(s64) value_to_number(value);
            (cast(*u64) data)[index] = unsigned_value;
        }
        return;
    }

    set_typed_array_element(object, index, value_to_number(value));
}

get_typed_array_element :: inline (object: *Gc_Object, index: int) -> float64 {
    data, length := get_typed_array_buffer_data(object);
    if !data return 0.0;

    total_length := get_typed_array_length(object);
    if index < 0 || index >= total_length return 0.0;

    if object.kind == {
        case .UINT8_ARRAY;         return cast(float64) data[index];
        case .INT8_ARRAY;          return cast(float64) (cast(*s8) data)[index];
        case .UINT8_CLAMPED_ARRAY; return cast(float64) data[index];
        case .UINT16_ARRAY;        return cast(float64) (cast(*u16) data)[index];
        case .INT16_ARRAY;         return cast(float64) (cast(*s16) data)[index];
        case .UINT32_ARRAY;        return cast(float64) (cast(*u32) data)[index];
        case .INT32_ARRAY;         return cast(float64) (cast(*s32) data)[index];
        case .FLOAT32_ARRAY;       return cast(float64) (cast(*float32) data)[index];
        case .FLOAT64_ARRAY;       return cast(float64) (cast(*float64) data)[index];
        case .BIGINT64_ARRAY;      return cast(float64) (cast(*s64) data)[index];
        case .BIGUINT64_ARRAY;     return cast(float64) (cast(*u64) data)[index];
    }

    return 0.0;
}

set_typed_array_element :: inline (object: *Gc_Object, index: int, value: float64) {
    data, length := get_typed_array_buffer_data(object);
    if !data return;

    total_length := get_typed_array_length(object);
    if index < 0 || index >= total_length return;

    if object.kind == {
        case .UINT8_ARRAY;         data[index] = cast,no_check(u8) cast,no_check(s64) value;
        case .INT8_ARRAY;          (cast(*s8) data)[index] = cast,no_check(s8) cast,no_check(s64) value;
        case .UINT8_CLAMPED_ARRAY; data[index] = cast(u8) max(cast(float64) 0.0, min(cast(float64) 255.0, value));
        case .UINT16_ARRAY;        (cast(*u16) data)[index] = cast,no_check(u16) cast,no_check(s64) value;
        case .INT16_ARRAY;         (cast(*s16) data)[index] = cast,no_check(s16) cast,no_check(s64) value;
        case .UINT32_ARRAY;        (cast(*u32) data)[index] = cast,no_check(u32) cast,no_check(s64) value;
        case .INT32_ARRAY;         (cast(*s32) data)[index] = cast,no_check(s32) cast,no_check(s64) value;
        case .FLOAT32_ARRAY;       (cast(*float32) data)[index] = cast(float32) value;
        case .FLOAT64_ARRAY;       (cast(*float64) data)[index] = cast(float64) value;
        case .BIGINT64_ARRAY;      (cast(*s64) data)[index] = cast,no_check(s64) value;
        case .BIGUINT64_ARRAY;     (cast(*u64) data)[index] = cast,no_check(u64) cast,no_check(s64) value;
    }
}

delete_property :: (vm: *Vm, object: *Gc_Object, name: string) -> bool {
    if (object.kind == .ARRAY || is_typed_array(object.kind)) && name == "length" {
        return false;
    }
    if name == "prototype" {
        if object.prototype == vm.function_prototype || (object.realm && object.realm.globals.count > 0) {
            return false;
        }
    }

    if object.shape && object.shape.has_attributes {
        found_config, config_val := lookup_property(vm, object, make_attr_name("attr_configurable_", name));
        if found_config && config_val.type == .BOOLEAN && !config_val.boolean {
            return false;
        }
    }

    if object.kind == .GLOBAL_PROXY {
        if name == "undefined" || name == "NaN" || name == "Infinity" return false;

        if global_has_own_property(vm, object, name) {
            _, _, configurable := get_global_property_attributes(vm, object, name);
            if !configurable return false;
        }

        found, index := get_global_index(vm, name);
        target_realm := ifx object.realm then object.realm else vm.current_realm;
        if found {
            target_realm.globals[index] = .{ type = .EMPTY };
            clear_global_property_attributes(vm, object, name);
            return true;
        }
    }

    if object.shape {
        offset_pointer := table_find_pointer(*object.shape.property_offsets, name);
        if offset_pointer && offset_pointer.* < object.fields.count {
            object.fields[offset_pointer.*] = .{ type = .EMPTY };
            return true;
        }
    }

    parsed_index, success := string_to_int(name);
    if success && parsed_index >= 0 && parsed_index < object.elements.count {
        object.elements[parsed_index] = .{ type = .EMPTY };
        if object.mapped_registers_data && parsed_index < object.mapped_parameter_count {
            if parsed_index == 0 && object.mapped_parameter_count == 1 {
                object.mapped_registers_data = null;
                object.mapped_parameter_count = 0;
            }
        }
        return true;
    }
    return true;
}

#scope_file

strict_callee_thrower :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    throw_exception(vm, "TypeError: 'callee' cannot be accessed on strict mode arguments");
    return .{};
}

sync_argument_local :: inline (function: *Bytecode_Function, registers_data: *Value, local_index: int) {
    if (function.flags & .USES_ARGUMENTS) && !(function.flags & .IS_STRICT) {
        if local_index < function.arguments_count {
            args_val := registers_data[function.arguments_register];
            if args_val.type == .OBJECT && args_val.object && args_val.object.mapped_registers_data && local_index < args_val.object.mapped_parameter_count && local_index < args_val.object.elements.count {
                if args_val.object.shape {
                    if args_val.object.shape.has_attributes {
                        offset_writ, found_writ := shape_lookup_property(args_val.object.shape, make_attr_name("attr_writable_", tprint("%", local_index)), -1);
                        if found_writ && offset_writ < args_val.object.fields.count && args_val.object.fields[offset_writ].type == .BOOLEAN && !args_val.object.fields[offset_writ].boolean return;
                    }
                    if args_val.object.shape.has_accessors {
                        offset_g, found_g := shape_lookup_property(args_val.object.shape, tprint("%__getter__", local_index), -1);
                        if found_g && offset_g < args_val.object.fields.count && args_val.object.fields[offset_g].type != .EMPTY return;
                        offset_s, found_s := shape_lookup_property(args_val.object.shape, tprint("%__setter__", local_index), -1);
                        if found_s && offset_s < args_val.object.fields.count && args_val.object.fields[offset_s].type != .EMPTY return;
                    }
                }
                args_val.object.elements[local_index] = registers_data[local_index];
            }
        }
    }
}

clean_up_frame_environments :: (vm: *Vm, environment: *Environment, base_environment: *Environment) {
    if environment.is_captured {
        environment.next = vm.gc.environments;
        if vm.gc.environments vm.gc.environments.previous = environment;
        environment.previous = null;
        vm.gc.environments       = environment;
        vm.gc.environment_count += 1;
    } else {
        environment.next               = vm.gc.environment_pool;
        environment.previous           = null;
        vm.gc.environment_pool = environment;
    }

    if base_environment && base_environment != environment {
        if base_environment.is_captured {
            base_environment.next = vm.gc.environments;
            if vm.gc.environments vm.gc.environments.previous = base_environment;
            base_environment.previous = null;
            vm.gc.environments       = base_environment;
            vm.gc.environment_count += 1;
        } else {
            base_environment.next               = vm.gc.environment_pool;
            base_environment.previous           = null;
            vm.gc.environment_pool = base_environment;
        }
    }
}

with_has_binding :: (vm: *Vm, object: *Gc_Object, name: string) -> bool {
    found := has_property(vm, object, name);
    if vm.has_exception || !found return false;

    unscopables := get_property_or_undefined(vm, object, "@@Symbol.unscopables");
    if vm.has_exception return false;

    if (unscopables.type == .OBJECT || unscopables.type == .ARRAY || unscopables.type == .FUNCTION || unscopables.type == .NATIVE_FUNCTION) && unscopables.object {
        blocked := get_property_or_undefined(vm, unscopables.object, name);
        if vm.has_exception return false;
        if is_truthy(blocked) return false;
    }

    return true;
}

execute_function_internal :: (vm: *Vm, initial_function: *Bytecode_Function, initial_call_final_arguments: [] Value, initial_this_value: Value, initial_generator: *Gc_Object, initial_parent_environment: *Environment, initial_callee_value: Value, initial_inherited_with_count: int, initial_new_target: Value, $profile: bool) -> Value {
    start_frame_count := vm.call_frames.count;

    function             := initial_function;
    call_final_arguments := initial_call_final_arguments;
    this_value           := initial_this_value;
    generator            := initial_generator;
    parent_environment   := initial_parent_environment;
    callee_value         := initial_callee_value;
    new_target_value     := initial_new_target;

    vm.current_function  = initial_function;

    old_realm := vm.current_realm;
    if generator && generator.realm {
        vm.current_realm = generator.realm;
    }
    defer vm.current_realm = old_realm;

    environment: *Environment;

    registers:      [] Value;
    registers_data: *Value;

    try_stack: *[..] Try_Context;

    initial_with_count_entry := vm.with_objects.count;
    defer vm.with_objects.count = initial_with_count_entry;

    initial_try_count: s64;
    initial_with_count: int;
    with_search_floor: int;
    inherited_with_count := initial_inherited_with_count;

    constants_data: *Value;

    instructions_pointer: *Instruction;
    instruction_count:    int;

    pc_pointer: *Instruction;
    pc_end:     *Instruction;

    globals_data: *Value;

    last_value: Value;
    base_environment:   *Environment;

    needs_frame_init := true;

    while true {
        if needs_frame_init {
            vm.current_function = function;

            if vm.call_stack.count >= 200 {
                throw_exception(vm, "RangeError: Maximum call stack size exceeded");
                needs_frame_init = false;
                continue;
            }

            environment = allocate_environment(vm);
            base_environment = environment;

            environment.parent      = parent_environment;
            environment.is_captured = false;

            array_add(*vm.call_stack, environment);

            if !(function.flags & .IS_STRICT) {
                if this_value.type == .UNDEFINED || this_value.type == .NULL || this_value.type == .EMPTY {
                    found, index := get_global_index(vm, "globalThis");
                    if found && index < vm.current_realm.globals.count {
                        this_value = vm.current_realm.globals[index];
                    }
                } else if this_value.type == .BOOLEAN || this_value.type == .NUMBER || this_value.type == .STRING || this_value.type == .BIGINT || this_value.type == .SYMBOL {
                    this_value = object_constructor(vm, .{}, .[this_value], false);
                }
            }

            if (function.flags & .ARROW) && parent_environment environment.this_value = parent_environment.this_value;
            else                                       environment.this_value = this_value;

            if (function.flags & (.ARROW | .EVAL_CODE)) != 0 && parent_environment {
                environment.home_object = parent_environment.home_object;
            } else if callee_value.type == .FUNCTION && callee_value.object {
                environment.home_object = callee_value.object.home_object;
            } else {
                environment.home_object = null;
            }

            if (function.flags & (.ARROW | .EVAL_CODE)) != 0 && parent_environment {
                environment.new_target = parent_environment.new_target;
            } else {
                environment.new_target = new_target_value;
            }

            program_counter := 0;

            try_stack         = *vm.try_context_stack;
            initial_try_count = try_stack.count;
            initial_with_count = vm.with_objects.count;
            with_search_floor = max(0, initial_with_count - inherited_with_count);
            inherited_with_count = 0;

            if generator {
                registers      = generator.generator_registers;
                registers_data = registers.data;
                program_counter = generator.generator_pc;
                this_value     = generator.generator_this;
                if generator.generator_arguments.count > 0 {
                    call_final_arguments.data  = generator.generator_arguments.data;
                    call_final_arguments.count = generator.generator_arguments.count;
                }
            } else {
                if environment.values.allocated < function.locals_count array_resize(*environment.values, function.locals_count);
                else                                            environment.values.count = function.locals_count;

                registers      = environment.values;
                registers_data = registers.data;

                number_of_arguments_to_copy := function.arguments_count;

                if (function.flags & .REST_PARAMETER) number_of_arguments_to_copy -= 1;

                if call_final_arguments.count >= number_of_arguments_to_copy {
                    if number_of_arguments_to_copy > 0 memcpy(registers_data, call_final_arguments.data, number_of_arguments_to_copy * size_of(Value));
                } else {
                    if call_final_arguments.count > 0                           memcpy(registers_data, call_final_arguments.data, call_final_arguments.count * size_of(Value));
                    if number_of_arguments_to_copy > call_final_arguments.count memset(registers_data + call_final_arguments.count, 0, (number_of_arguments_to_copy - call_final_arguments.count) * size_of(Value));
                }

                if (function.flags & .REST_PARAMETER) {
                    rest_array      := allocate_object(vm);
                    rest_array.kind  = .ARRAY;

                    if !rest_array.prototype rest_array.prototype = vm.array_prototype;

                    for index: number_of_arguments_to_copy..call_final_arguments.count-1 {
                        array_add(*rest_array.elements, call_final_arguments[index]);
                        write_barrier(vm, rest_array, call_final_arguments[index]);
                    }

                    registers_data[number_of_arguments_to_copy] = .{ type = .ARRAY, object = rest_array };
                }

                if function.locals_count > function.arguments_count memset(registers.data + function.arguments_count, 0, (function.locals_count - function.arguments_count) * size_of(Value));
            }

            if (generator == null || generator.generator_pc == 0) && (function.flags & .USES_ARGUMENTS) {
                args_obj := allocate_object(vm);
                if !args_obj.prototype args_obj.prototype = vm.object_prototype;

                for index: 0..call_final_arguments.count-1 {
                    array_add(*args_obj.elements, call_final_arguments[index]);
                    write_barrier(vm, args_obj, call_final_arguments[index]);
                }

                set_own_property(vm, args_obj, "length", .{ type = .NUMBER, number = cast(float64) call_final_arguments.count });
                set_own_property(vm, args_obj, make_attr_name("attr_enumerable_", "length"), .{ type = .BOOLEAN, boolean = false });
                set_own_property(vm, args_obj, make_attr_name("attr_writable_", "length"), .{ type = .BOOLEAN, boolean = true });
                set_own_property(vm, args_obj, make_attr_name("attr_configurable_", "length"), .{ type = .BOOLEAN, boolean = true });

                if !(function.flags & .IS_STRICT) && !(function.flags & .NON_SIMPLE_PARAMS) && !(function.flags & .REST_PARAMETER) {
                    args_obj.mapped_registers_data = registers_data;
                    args_obj.mapped_parameter_count    = min(function.arguments_count, call_final_arguments.count);

                    function_value := callee_value;
                    if function_value.type != .FUNCTION && function_value.type != .NATIVE_FUNCTION {
                        function_object := allocate_object(vm);
                        function_object.bytecode_function = function;
                        function_object.prototype = vm.function_prototype;
                        function_value = Value.{ type = .FUNCTION, function = .{ function = function, environment = environment }, object = function_object };
                    }
                    set_own_property(vm, args_obj, "callee", function_value);
                    set_own_property(vm, args_obj, make_attr_name("attr_enumerable_", "callee"), .{ type = .BOOLEAN, boolean = false });
                    set_own_property(vm, args_obj, make_attr_name("attr_writable_", "callee"), .{ type = .BOOLEAN, boolean = true });
                    set_own_property(vm, args_obj, make_attr_name("attr_configurable_", "callee"), .{ type = .BOOLEAN, boolean = true });
                } else {
                    thrower := Value.{ type = .NATIVE_FUNCTION, native_function = strict_callee_thrower };
                    set_own_property(vm, args_obj, "callee__getter__", thrower);
                    set_own_property(vm, args_obj, "callee__setter__", thrower);
                    set_own_property(vm, args_obj, make_attr_name("attr_enumerable_", "callee"), .{ type = .BOOLEAN, boolean = false });
                    set_own_property(vm, args_obj, make_attr_name("attr_configurable_", "callee"), .{ type = .BOOLEAN, boolean = false });
                }

                found_iterator, iterator_value := lookup_property(vm, vm.array_prototype, "values");
                if found_iterator {
                    set_own_property(vm, args_obj, "@@Symbol.iterator", iterator_value);
                    set_own_property(vm, args_obj, make_attr_name("attr_enumerable_", "@@Symbol.iterator"), .{ type = .BOOLEAN, boolean = false });
                    set_own_property(vm, args_obj, make_attr_name("attr_writable_", "@@Symbol.iterator"), .{ type = .BOOLEAN, boolean = true });
                    set_own_property(vm, args_obj, make_attr_name("attr_configurable_", "@@Symbol.iterator"), .{ type = .BOOLEAN, boolean = true });
                }

                registers_data[function.arguments_register] = .{ type = .OBJECT, object = args_obj };
            }

            constants_data       = vm.program.constants.data;
            instructions_pointer = function.instructions.data;
            instruction_count    = function.instructions.count;

            pc_pointer = instructions_pointer + program_counter;
            pc_end     = instructions_pointer + instruction_count;

            globals_data = vm.current_realm.globals.data;
        }

        needs_frame_init = false;

        while !vm.has_exception && pc_pointer < pc_end {
            instruction := pc_pointer;
            pc_pointer += 1;

            #if profile {
                vm.profiler.instruction_counts[cast(int) instruction.op_code] += 1;
            }

            if #complete instruction.op_code == {
                case .LOAD_CONST;
                    registers_data[instruction.dest] = constants_data[instruction.imm];
                    last_value                       = registers_data[instruction.dest];

                case .LOAD_GLOBAL;
                    global_value := vm.current_realm.globals[instruction.imm];
                    if global_value.type == .EMPTY {
                        throw_exception(vm, tprint("ReferenceError: % is not defined", vm.program.globals[instruction.imm]));
                    } else {
                        registers_data[instruction.dest] = global_value;
                        last_value                       = global_value;
                    }

                case .LOAD_GLOBAL_SAFE;
                    global_value := vm.current_realm.globals[instruction.imm];
                    if global_value.type == .EMPTY global_value = .{ type = .UNDEFINED };
                    registers_data[instruction.dest] = global_value;
                    last_value                       = global_value;

                case .STORE_GLOBAL;
                    global_name := vm.program.globals[instruction.imm];
                    if global_name == "NaN" || global_name == "undefined" || global_name == "Infinity" {
                        is_strict := (function.flags & .IS_STRICT) != 0;
                        if is_strict {
                            throw_exception(vm, tprint("TypeError: Cannot assign to read-only property '%' of object '#<Object>'", global_name));
                        }
                    } else {
                        is_declaration := instruction.arg2 != 0;
                        is_strict := (function.flags & .IS_STRICT) != 0;
                        was_empty := vm.current_realm.globals[instruction.imm].type == .EMPTY;
                        if !is_declaration && is_strict && was_empty {
                            throw_exception(vm, tprint("ReferenceError: % is not defined", global_name));
                        } else {
                            if !is_declaration && !was_empty {
                                global_object := get_global_object(vm);
                                if global_object && global_object.shape && global_object.shape.has_attributes {
                                    writable, _, _ := get_global_property_attributes(vm, global_object, global_name);
                                    if !writable {
                                        if is_strict {
                                            throw_exception(vm, tprint("TypeError: Cannot assign to read-only property '%' of object '#<Object>'", global_name));
                                        }
                                        break;
                                    }
                                }
                            }
                            vm.current_realm.globals[instruction.imm] = registers_data[instruction.arg1];
                            last_value                                 = vm.current_realm.globals[instruction.imm];
                            if !is_declaration && was_empty {
                                global_object := get_global_object(vm);
                                set_global_property_attributes(vm, global_object, global_name, writable = true, enumerable = true, configurable = true);
                            }
                        }
                    }

                case .LOAD_LOCAL;
                    if registers_data[instruction.imm].type == .EMPTY {
                        throw_exception(vm, "ReferenceError: Cannot access lexical variable before initialization");
                        break;
                    }
                    registers_data[instruction.dest] = registers_data[instruction.imm];
                    last_value                       = registers_data[instruction.dest];

                case .STORE_LOCAL;
                    registers_data[instruction.imm] = registers_data[instruction.arg1];
                    last_value                      = registers_data[instruction.imm];
                    sync_argument_local(function, registers_data, instruction.imm);

                case .LOAD_UPVALUE;
                    level   := instruction.imm >> 16;
                    index   := instruction.imm & 0xFFFF;
                    current := environment;

                    if level == 1 {
                        if current current = current.parent;
                    } else if level == 2 {
                        if current current = current.parent;
                        if current current = current.parent;
                    } else {
                        for 1..level {
                            if current current = current.parent;
                        }
                    }
                    if current && index < current.values.count {
                        if current.values.data[index].type == .EMPTY {
                            throw_exception(vm, "ReferenceError: Cannot access lexical variable before initialization");
                            break;
                        }
                        registers_data[instruction.dest] = current.values.data[index];
                    } else {
                        registers_data[instruction.dest] = .{ type = .UNDEFINED };
                    }

                    last_value = registers_data[instruction.dest];

                case .STORE_UPVALUE;
                    level   := instruction.imm >> 16;
                    index   := instruction.imm & 0xFFFF;
                    current := environment;

                    if level == 1 {
                        if current current = current.parent;
                    } else if level == 2 {
                        if current current = current.parent;
                        if current current = current.parent;
                    } else {
                        for 1..level {
                            if current current = current.parent;
                        }
                    }

                    if current && index < current.values.count {
                        current.values.data[index] = registers_data[instruction.arg1];
                    }

                    last_value = registers_data[instruction.arg1];

                case .LOAD_THIS;
                    registers_data[instruction.dest] = environment.this_value;
                    last_value                       = registers_data[instruction.dest];

                case .LOAD_FUNC;
                    registers_data[instruction.dest].type                 = .FUNCTION;
                    registers_data[instruction.dest].function.function    = vm.program.functions[instruction.imm];
                    registers_data[instruction.dest].function.environment = environment;

                    current := environment;
                    while current {
                        if current.is_captured break;

                        current.is_captured = true;
                        current             = current.parent;
                    }

                    loaded_function := vm.program.functions[instruction.imm];

                    function_object                   := allocate_object(vm);
                    function_object.bytecode_function = loaded_function;
                    if (loaded_function.flags & .ASYNC) && (loaded_function.flags & .GENERATOR) {
                        function_object.prototype = vm.async_generator_function_prototype;
                    } else if loaded_function.flags & .ASYNC {
                        function_object.prototype = vm.async_function_prototype;
                    } else if loaded_function.flags & .GENERATOR {
                        function_object.prototype = vm.generator_function_prototype;
                    } else {
                        function_object.prototype = vm.function_prototype;
                    }

                    registers_data[instruction.dest].object = function_object;
                    func_len := loaded_function.arguments_count;
                    if (loaded_function.flags & .REST_PARAMETER) && func_len > 0 {
                        func_len -= 1;
                    }
                    set_own_property(vm, function_object, "length", .{ type = .NUMBER, number = cast(float64) func_len });
                    set_own_property(vm, function_object, "name", .{ type = .STRING, s = loaded_function.name });

                    if !(loaded_function.flags & .ARROW) {
                        if (loaded_function.flags & .ASYNC) && (loaded_function.flags & .GENERATOR) {
                            prototype_object := allocate_object(vm);
                            found_prototype, prototype_value := lookup_property(vm, vm.async_generator_function_prototype, "prototype");
                            if found_prototype && prototype_value.type == .OBJECT {
                                prototype_object.prototype = prototype_value.object;
                            } else {
                                prototype_object.prototype = vm.object_prototype;
                            }
                            set_own_property(vm, function_object, "prototype", .{ type = .OBJECT, object = prototype_object });
                        } else if loaded_function.flags & .GENERATOR {
                            prototype_object := allocate_object(vm);
                            found_prototype, prototype_value := lookup_property(vm, vm.generator_function_prototype, "prototype");
                            if found_prototype && prototype_value.type == .OBJECT {
                                prototype_object.prototype = prototype_value.object;
                            } else {
                                prototype_object.prototype = vm.object_prototype;
                            }
                            set_own_property(vm, function_object, "prototype", .{ type = .OBJECT, object = prototype_object });
                        } else if !(loaded_function.flags & .ASYNC) {
                            prototype_object           := allocate_object(vm);
                            prototype_object.prototype  = vm.object_prototype;

                            prototype_value := Value.{
                                type   = .OBJECT,
                                object = prototype_object,
                            };

                            set_own_property(vm, function_object, "prototype", prototype_value);
                            set_own_property(vm, prototype_object, "constructor", registers_data[instruction.dest]);
                            set_own_property(vm, prototype_object, make_attr_name("attr_enumerable_", "constructor"), .{ type = .BOOLEAN, boolean = false });
                        }
                    }

                    last_value = registers_data[instruction.dest];

                case .ADD;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type   = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number + value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_addition(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .SUB;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number - value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_subtraction(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .MUL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number * value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_multiply(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .DIV;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number / value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_divide(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .MOD;
                    registers_data[instruction.dest] = values_modulo(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .EXPONENTIATION;
                    registers_data[instruction.dest] = values_exponentiation(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .CALL;
                    callee          := *registers_data[instruction.arg1];
                    call_this_value := ifx instruction.arg2 != 65535 registers_data[instruction.arg2] else Value.{};
                    arguments_count := instruction.imm & 0xFFFF;

                    first_argument_register := instruction.imm >> 16;

                    final_arguments: [] Value;
                    final_arguments.data  = *registers_data[first_argument_register];
                    final_arguments.count = arguments_count;

                    if callee.type == .FUNCTION && !(callee.function.function.flags & .GENERATOR) && !(callee.function.function.flags & .ASYNC) {
                        frame: Call_Frame;
                        frame.function             = function;
                        frame.environment                  = environment;
                        frame.registers            = registers;
                        frame.registers_data       = registers_data;
                        frame.instructions_pointer = instructions_pointer;
                        frame.pc_pointer           = pc_pointer;
                        frame.pc_end               = pc_end;
                        frame.dest_register        = instruction.dest;
                        frame.initial_try_count    = initial_try_count;
                        frame.initial_with_count   = initial_with_count;
                        frame.with_search_floor    = with_search_floor;
                        frame.generator            = generator;
                        frame.realm                = vm.current_realm;
                        frame.callee_value         = callee_value;

                        array_add(*vm.call_frames, frame);

                        callee_realm := ifx callee.object && callee.object.realm then callee.object.realm else vm.current_realm;
                        vm.current_realm     = callee_realm;
                        globals_data         = vm.current_realm.globals.data;

                        function             = callee.function.function;
                        call_final_arguments = final_arguments;
                        this_value           = call_this_value;
                        parent_environment   = callee.function.environment;
                        generator            = null;
                        callee_value         = callee.*;
                        new_target_value     = .{ type = .UNDEFINED };

                        needs_frame_init = true;
                        break;
                    }
                    else {
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        registers_data[instruction.dest] = call_value(vm, call_this_value, callee.*, final_arguments, false);
                        constants_data                   = vm.program.constants.data;
                        globals_data                     = vm.current_realm.globals.data;
                    }

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .NEW_CALL;
                    callee          := registers_data[instruction.arg1];
                    call_this_value := ifx instruction.arg2 != 65535 registers_data[instruction.arg2] else Value.{};
                    arguments_count := instruction.imm & 0xFFFF;

                    first_argument_register := instruction.imm >> 16;

                    final_arguments: [] Value;
                    final_arguments.data  = *registers_data[first_argument_register];
                    final_arguments.count = arguments_count;

                    vm.current_function = function;
                    vm.current_pc       = pc_pointer;
                    registers_data[instruction.dest] = call_value(vm, call_this_value, callee, final_arguments, true);
                    constants_data                   = vm.program.constants.data;
                    globals_data                     = vm.current_realm.globals.data;

                    run_microtasks(vm);

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .NEW_OBJECT;
                    object := allocate_object(vm);

                    registers_data[instruction.dest].type   = .OBJECT;
                    registers_data[instruction.dest].object = object;

                    last_value = registers_data[instruction.dest];

                case .SET_FIELD;
                    target_val := *registers_data[instruction.dest];
                    if target_val.type == .NULL || target_val.type == .UNDEFINED {
                        type_str := ifx target_val.type == .NULL then "null" else "undefined";
                        property_name := vm.program.property_names[instruction.imm];
                        throw_exception(vm, tprint("TypeError: Cannot set property '%' of %", property_name, type_str));
                        break;
                    }

                    object := target_val.object;

                    if object {
                        property_name := vm.program.property_names[instruction.imm];

                        if object.kind == .GLOBAL_PROXY {
                            is_strict := (function.flags & .IS_STRICT) != 0;
                            if property_name == "Infinity" || property_name == "NaN" || property_name == "undefined" {
                                if is_strict {
                                    throw_exception(vm, tprint("TypeError: Cannot assign to read-only property '%' of object '#<Object>'", property_name));
                                }
                                break;
                            }

                            if global_has_own_property(vm, object, property_name) {
                                writable, _, _ := get_global_property_attributes(vm, object, property_name);
                                if !writable {
                                    if is_strict {
                                        throw_exception(vm, tprint("TypeError: Cannot assign to read-only property '%' of object '#<Object>'", property_name));
                                    }
                                    break;
                                }
                            }

                            target_realm := ifx object.realm then object.realm else vm.current_realm;
                            found_existing, existing_index := get_global_index(vm, property_name);
                            is_new_property := !found_existing || target_realm.globals[existing_index].type == .EMPTY;

                            global_index := get_or_add_global_index(vm, property_name);
                            target_realm.globals[global_index] = registers_data[instruction.arg1];

                            if is_new_property {
                                set_global_property_attributes(vm, object, property_name, writable = true, enumerable = true, configurable = true);
                            }
                        } else {
                            pic_set_field :: (vm: *Vm, object: *Gc_Object, offset: s32, value: Value) #expand {
                                if offset < object.fields.count {
                                    object.fields.data[offset] = value;

                                    write_barrier(vm, object, value);
                                } else {
                                    while object.fields.count <= offset array_add(*object.fields, .{});

                                    object.fields.data[offset] = value;

                                    write_barrier(vm, object, value);
                                }
                            }

                            pic_hit   := false;
                            pic_count := instruction.inline_cache.count;

                            for cache_index: 0..pic_count - 1 {
                                if instruction.inline_cache.shapes[cache_index] == object.shape {
                                    if object.shape && object.shape.has_attributes {
                                        found_writable, writable_value := lookup_property(vm, object, make_attr_name("attr_writable_", property_name));
                                        if found_writable && writable_value.type == .BOOLEAN && !writable_value.boolean {
                                            pic_hit = true;
                                            break;
                                        }
                                    }

                                    pic_set_field(vm, object, instruction.inline_cache.offsets[cache_index], registers_data[instruction.arg1]);
                                    if instruction.inline_cache.target_shapes[cache_index] object.shape = instruction.inline_cache.target_shapes[cache_index];
                                    pic_hit = true;
                                    break;
                                }
                            }

                            if !pic_hit {
                                if !object.shape object.shape = vm.root_shape;

                                incoming_shape := object.shape;

                                set_object_property(vm, object, property_name, registers_data[instruction.arg1], instruction.imm);

                                if incoming_shape {
                                    offset, shape_found := shape_lookup_property(object.shape, property_name, instruction.imm);

                                    if shape_found {
                                        add_inline_cache(*instruction.inline_cache, incoming_shape, cast(s32) offset, object.shape);
                                    }
                                }
                            }
                        }
                    }

                    last_value = registers_data[instruction.arg1];

                case .GET_FIELD;
                    value         := *registers_data[instruction.arg1];
                    property_name := vm.program.property_names[instruction.imm];

                    vm.last_looked_up_property = property_name;

                    if value.type == .NULL || value.type == .UNDEFINED {
                        type_str := ifx value.type == .NULL then "null" else "undefined";
                        throw_exception(vm, tprint("TypeError: Cannot read property '%' of %", property_name, type_str));
                        break;
                    }

                    if (value.type == .OBJECT || value.type == .ARRAY) && value.object {
                        object := value.object;

                        pic_hit   := false;
                        pic_count := instruction.inline_cache.count;

                        for cache_index: 0..pic_count - 1 {
                            if instruction.inline_cache.shapes[cache_index] == object.shape {
                                offset := instruction.inline_cache.offsets[cache_index];
                                if offset < object.fields.count && object.fields.data[offset].type != .EMPTY {
                                    registers_data[instruction.dest] = object.fields.data[offset];
                                    pic_hit = true;
                                }
                                break;
                            }
                        }

                        if !pic_hit {
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, object, property_name, instruction.imm, has_receiver = true, receiver = value.*);

                            if object.shape {
                                offset, shape_found := shape_lookup_property(object.shape, property_name, instruction.imm);

                                if shape_found {
                                    add_inline_cache(*instruction.inline_cache, object.shape, cast(s32) offset);
                                }
                            }
                        }
                    } else if value.type == .STRING {
                        if property_name == "length" {
                            registers_data[instruction.dest].type   = .NUMBER;
                            registers_data[instruction.dest].number = cast(float64) value.s.count;
                        } else {
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, vm.string_prototype, property_name, instruction.imm, has_receiver = true, receiver = value.*);
                        }
                    } else if value.type == .OBJECT || value.type == .ARRAY || value.type == .GENERATOR || value.type == .SYMBOL {
                        current := ifx value.type == .GENERATOR value.generator_object else value.object;

                        if current && current.kind == .GLOBAL_PROXY {
                            found, global_index := get_global_index(vm, property_name);
                            target_realm := ifx current.realm then current.realm else vm.current_realm;

                            if found && target_realm.globals[global_index].type != .EMPTY {
                                registers_data[instruction.dest] = target_realm.globals[global_index];
                                if property_name == "globalThis" && registers_data[instruction.dest].type == .OBJECT {
                                    registers_data[instruction.dest].object.kind = .GLOBAL_PROXY;
                                }
                            } else {
                                registers_data[instruction.dest] = .{ type = .UNDEFINED };
                            }
                        } else if current {
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, current, property_name, instruction.imm, has_receiver = true, receiver = value.*);
                        } else {
                            registers_data[instruction.dest] = .{ type = .UNDEFINED };
                        }
                    } else if value.type == .FUNCTION || value.type == .NATIVE_FUNCTION {
                        current := value.object;
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        if current {
                            registers_data[instruction.dest] = get_property_or_undefined(vm, current, property_name, instruction.imm, has_receiver = true, receiver = value.*);
                        } else {
                            registers_data[instruction.dest] = get_property_or_undefined(vm, vm.function_prototype, property_name, instruction.imm, has_receiver = true, receiver = value.*);
                        }
                    } else if value.type == .NUMBER {
                        registers_data[instruction.dest] = get_property_or_undefined(vm, vm.number_prototype, property_name, instruction.imm);
                    } else if value.type == .BOOLEAN {
                        registers_data[instruction.dest] = get_property_or_undefined(vm, vm.boolean_prototype, property_name, instruction.imm);
                    } else if value.type == .BIGINT {
                        registers_data[instruction.dest] = get_property_or_undefined(vm, vm.bigint_prototype, property_name, instruction.imm, has_receiver = true, receiver = value.*);
                    } else {
                        registers_data[instruction.dest] = .{ type = .UNDEFINED };
                    }

                    last_value = registers_data[instruction.dest];

                case .DELETE_PROPERTY;
                    object_value := registers_data[instruction.arg1];
                    property_name: string;
                    if instruction.imm == -1 {
                        property_value := registers_data[instruction.arg2];
                        if property_value.type == .SYMBOL {
                            property_name = get_symbol_string_key(*property_value, vm);
                        } else {
                            property_name = value_to_string(vm, property_value);
                        }
                    } else {
                        property_name = vm.program.property_names[instruction.imm];
                    }

                    success := true;
                    if object_value.type == .OBJECT || object_value.type == .ARRAY || object_value.type == .FUNCTION || object_value.type == .NATIVE_FUNCTION {
                        object := object_value.object;
                        if object {
                            success = delete_property(vm, object, property_name);
                        }
                    } else if object_value.type == .UNDEFINED || object_value.type == .NULL {
                        throw_exception(vm, tprint("TypeError: Cannot delete property '%' of %", property_name, value_to_string(vm, object_value)));
                        break;
                    }

                    if !success && (function.flags & .IS_STRICT) {
                        throw_exception(vm, tprint("TypeError: Cannot delete property '%'", property_name));
                        break;
                    }

                    registers_data[instruction.dest].type = .BOOLEAN;
                    registers_data[instruction.dest].boolean = success;
                    last_value = registers_data[instruction.dest];

                case .DELETE_GLOBAL;
                    name := vm.program.globals[instruction.imm];
                    success := true;
                    if name == "undefined" || name == "NaN" || name == "Infinity" {
                        success = false;
                    } else {
                        global_object := get_global_object(vm);
                        if global_has_own_property(vm, global_object, name) {
                            _, _, configurable := get_global_property_attributes(vm, global_object, name);
                            if !configurable {
                                success = false;
                            } else {
                                found, index := get_global_index(vm, name);
                                if found {
                                    vm.current_realm.globals[index] = .{ type = .EMPTY };
                                }
                                clear_global_property_attributes(vm, global_object, name);
                            }
                        }
                    }

                    if !success && (function.flags & .IS_STRICT) {
                        throw_exception(vm, tprint("TypeError: Cannot delete property '%'", name));
                        break;
                    }

                    registers_data[instruction.dest].type = .BOOLEAN;
                    registers_data[instruction.dest].boolean = success;
                    last_value = registers_data[instruction.dest];

                case .NEW_ARRAY;
                    object           := allocate_object(vm);
                    object.kind       = .ARRAY;
                    object.prototype  = vm.array_prototype;

                    if instruction.imm > 0 array_resize(*object.elements, instruction.imm);

                    registers_data[instruction.dest].type   = .ARRAY;
                    registers_data[instruction.dest].object = object;

                    last_value = registers_data[instruction.dest];

                case .ARRAY_GET;
                    value    := *registers_data[instruction.arg1];
                    property := *registers_data[instruction.arg2];

                    if value.type == .OBJECT || value.type == .ARRAY || value.type == .SYMBOL || value.type == .FUNCTION || value.type == .NATIVE_FUNCTION || value.type == .GENERATOR {
                        object := ifx value.type == .GENERATOR then value.generator_object else value.object;

                        if property.type == .NUMBER {
                            index  := cast(int) property.number;
                            if object {
                                if cast(float64) index == property.number && index >= 0 && index < 1048576 {
                                    if is_typed_array(object.kind) {
                                        length := get_typed_array_length(object);
                                        if index >= 0 && index < length {
                                            registers_data[instruction.dest] = get_typed_array_value(vm, object, index);
                                        } else {
                                            registers_data[instruction.dest] = .{ type = .UNDEFINED };
                                        }
                                    } else {
                                        if index >= 0 && index < object.elements.count && object.elements[index].type != .EMPTY && !(object.shape && object.shape.has_accessors) {
                                            registers_data[instruction.dest] = object.elements[index];
                                        } else {
                                            vm.current_function = function;
                                            vm.current_pc       = pc_pointer;
                                            registers_data[instruction.dest] = get_property_or_undefined(vm, object, value_to_string(vm, property.*), has_receiver = true, receiver = value.*);
                                        }
                                    }
                                } else {
                                    vm.current_function = function;
                                    vm.current_pc       = pc_pointer;
                                    registers_data[instruction.dest] = get_property_or_undefined(vm, object, value_to_string(vm, property.*), has_receiver = true, receiver = value.*);
                                }
                            } else {
                                registers_data[instruction.dest] = .{ type = .UNDEFINED };
                            }
                        } else if property.type == .STRING {
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, object, property.s, has_receiver = true, receiver = value.*);
                        } else if property.type == .SYMBOL {
                            symbol_name := get_symbol_string_key(property, vm);
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, object, symbol_name, has_receiver = true, receiver = value.*);
                        } else {
                            property_key := value_to_property_key(vm, property.*);
                            if vm.has_exception break;
                            vm.current_function = function;
                            vm.current_pc       = pc_pointer;
                            registers_data[instruction.dest] = get_property_or_undefined(vm, object, property_key, has_receiver = true, receiver = value.*);
                        }
                    } else if value.type == .STRING {
                        if property.type == .NUMBER {
                            index := cast(int) property.number;

                            if index >= 0 && index < value.s.count {
                                registers_data[instruction.dest].type = .STRING;
                                registers_data[instruction.dest].s  = slice(value.s, index, 1);
                            } else {
                                registers_data[instruction.dest] = .{ type = .UNDEFINED };
                            }
                        } else if property.type == .STRING {
                            if property.s == "length" {
                                registers_data[instruction.dest].type   = .NUMBER;
                                registers_data[instruction.dest].number = cast(float64) value.s.count;
                            } else {
                                registers_data[instruction.dest] = get_property_or_undefined(vm, vm.string_prototype, property.s);
                            }
                        } else {
                            registers_data[instruction.dest] = .{ type = .UNDEFINED };
                        }
                    } else {
                        registers_data[instruction.dest] = .{ type = .UNDEFINED };
                    }

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .ARRAY_SET;
                    object := registers_data[instruction.arg1].object;
                    index  := instruction.imm;

                    if object {
                        while object.elements.count <= index array_add(*object.elements, .{ type = .EMPTY });

                        object.elements[index] = registers_data[instruction.arg2];

                        write_barrier(vm, object, registers_data[instruction.arg2]);
                    }

                    last_value = registers_data[instruction.arg2];

                case .COMPUTED_SET; #through;
                case .COMPUTED_SET_GETTER; #through;
                case .COMPUTED_SET_SETTER; #through;
                case .COMPUTED_SET_METHOD; #through;
                case .COMPUTED_SET_METHOD_GETTER; #through;
                case .COMPUTED_SET_METHOD_SETTER;
                    object   := registers_data[instruction.dest].object;
                    property := *registers_data[instruction.arg1];
                    value    := registers_data[instruction.arg2];

                    if object {
                        prop_name := "";
                        raw_name  := "";
                        if property.type == .STRING {
                            prop_name = property.s;
                            raw_name  = property.s;
                        } else if property.type == .SYMBOL {
                            prop_name = get_symbol_string_key(property, vm);
                            raw_name  = prop_name;
                        } else if property.type == .NUMBER {
                            index := cast(int) property.number;
                            if cast(float64) index == property.number && index >= 0 && index < 1048576 {
                                if is_typed_array(object.kind) {
                                    length := get_typed_array_length(object);
                                    if index < length {
                                        set_typed_array_value(object, index, value);
                                    }
                                    last_value = value;
                                    break;
                                } else if instruction.op_code == .COMPUTED_SET && !(object.shape && (object.shape.has_accessors || object.shape.has_attributes)) {
                                    while object.elements.count <= index array_add(*object.elements, .{ type = .EMPTY });
                                    object.elements[index] = value;
                                    if object.mapped_registers_data && index < object.mapped_parameter_count {
                                        object.mapped_registers_data[index] = value;
                                    }
                                    write_barrier(vm, object, value);
                                    last_value = value;
                                    break;
                                }
                            }
                            prop_name = abstract_to_string(vm, property.*);
                            raw_name  = prop_name;
                            if vm.has_exception break;
                        } else {
                            prop_name = value_to_property_key(vm, property.*);
                            raw_name  = prop_name;
                            if vm.has_exception break;
                        }

                        dest_val := registers_data[instruction.dest];
                        if (instruction.op_code == .COMPUTED_SET_METHOD || instruction.op_code == .COMPUTED_SET_METHOD_GETTER || instruction.op_code == .COMPUTED_SET_METHOD_SETTER) && dest_val.type == .FUNCTION && raw_name == "prototype" {
                            throw_exception(vm, "TypeError: Cannot define static method named 'prototype'");
                            break;
                        }

                        if instruction.op_code == .COMPUTED_SET_GETTER || instruction.op_code == .COMPUTED_SET_METHOD_GETTER {
                            prop_name = tprint("%__getter__", prop_name);
                        } else if instruction.op_code == .COMPUTED_SET_SETTER || instruction.op_code == .COMPUTED_SET_METHOD_SETTER {
                            prop_name = tprint("%__setter__", prop_name);
                        }

                        set_object_property(vm, object, prop_name, value);

                        if instruction.op_code == .COMPUTED_SET_METHOD || instruction.op_code == .COMPUTED_SET_METHOD_GETTER || instruction.op_code == .COMPUTED_SET_METHOD_SETTER {
                            set_object_property(vm, object, make_attr_name("attr_enumerable_", raw_name), .{ type = .BOOLEAN, boolean = false });
                        }
                    }

                    last_value = value;

                case .RETURN;
                    if (function.flags & .USES_ARGUMENTS) && !(function.flags & .IS_STRICT) {
                        args_val := registers_data[function.arguments_register];
                        if args_val.type == .OBJECT && args_val.object {
                            args_val.object.mapped_registers_data = null;
                            args_val.object.mapped_parameter_count    = 0;
                        }
                    }

                    if generator {
                        if generator.kind == .ASYNC_EXECUTION promise_resolve_inner(vm, generator.async_promise, registers_data[instruction.arg1]);

                        generator.generator_closed = true;
                    }

                    return_value := registers_data[instruction.arg1];

                    vm.call_stack.count -= 1;
                    clean_up_frame_environments(vm, environment, base_environment);

                    if vm.call_frames.count == start_frame_count {
                        try_stack.count = initial_try_count;
                        vm.with_objects.count = initial_with_count;
                        return return_value;
                    } else {
                        try_stack.count = initial_try_count;
                        vm.with_objects.count = initial_with_count;
                        vm.call_frames.count -= 1;
                        frame := *vm.call_frames.data[vm.call_frames.count];

                        function             = frame.function;
                        vm.current_function  = function;
                        environment                  = frame.environment;
                        base_environment     = frame.environment;
                        registers            = frame.registers;
                        registers_data       = frame.registers_data;
                        try_stack            = *vm.try_context_stack;
                        initial_try_count    = frame.initial_try_count;
                        initial_with_count   = frame.initial_with_count;
                        with_search_floor    = frame.with_search_floor;
                        constants_data       = vm.program.constants.data;
                        instructions_pointer = frame.instructions_pointer;
                        pc_pointer           = frame.pc_pointer;
                        pc_end               = frame.pc_end;
                        if frame.realm vm.current_realm = frame.realm;
                        globals_data         = vm.current_realm.globals.data;
                        generator            = frame.generator;
                        callee_value         = frame.callee_value;

                        registers_data[frame.dest_register] = return_value;
                        last_value = return_value;
                        needs_frame_init = false;

                        break;
                    }

                case .EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number == value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_equal(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .NOT_EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = (isnan(value_1.number) || isnan(value_2.number) || value_1.number != value_2.number);
                    else                                        registers_data[instruction.dest].boolean = !values_equal(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .LESS_THAN;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number < value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_less_than(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .GREATER_THAN;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number > value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_greater_than(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .LESS_THAN_EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number <= value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_less_than_equal(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .GREATER_THAN_EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number >= value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_greater_than_equal(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .STRICT_EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = value_1.number == value_2.number;
                    else                                        registers_data[instruction.dest].boolean = values_strict_equal(value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .STRICT_NOT_EQUAL;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type = .BOOLEAN;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER registers_data[instruction.dest].boolean = (isnan(value_1.number) || isnan(value_2.number) || value_1.number != value_2.number);
                    else                                        registers_data[instruction.dest].boolean = !values_strict_equal(value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .INSTANCEOF;
                    left  := *registers_data[instruction.arg1];
                    right := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type    = .BOOLEAN;
                    registers_data[instruction.dest].boolean = false;

                    if (right.type == .OBJECT || right.type == .FUNCTION || right.type == .NATIVE_FUNCTION) && right.object {
                        found, target_protototype_value := lookup_property(vm, right.object, "prototype");

                        if found && (target_protototype_value.type == .OBJECT || target_protototype_value.type == .ARRAY) && target_protototype_value.object {
                            target_prototype := target_protototype_value.object;

                            current: *Gc_Object;
                            if left.type == {
                                case .OBJECT;          current = left.object;
                                case .ARRAY;           current = left.object;
                                case .FUNCTION;        current = left.object;
                                case .NATIVE_FUNCTION; current = left.object;
                                case .GENERATOR;       current = left.generator_object;
                            }

                            while current {
                                current = current.prototype;

                                if current == target_prototype {
                                    registers_data[instruction.dest].boolean = true;
                                    break;
                                }
                            }
                        }
                    }

                    last_value = registers_data[instruction.dest];

                case .IN;
                    left  := *registers_data[instruction.arg1];
                    right := *registers_data[instruction.arg2];

                    registers_data[instruction.dest].type    = .BOOLEAN;
                    registers_data[instruction.dest].boolean = false;

                    if (right.type == .OBJECT || right.type == .ARRAY || right.type == .FUNCTION || right.type == .NATIVE_FUNCTION) && right.object {
                        name := value_to_string(vm, left.*);
                        if !vm.has_exception {
                            registers_data[instruction.dest].boolean = has_property(vm, right.object, name);
                        }
                    } else if right.type != .UNDEFINED && right.type != .NULL {
                        throw_exception(vm, "TypeError: Cannot use 'in' operator to search in a non-object");
                    }

                    last_value = registers_data[instruction.dest];

                case .BITWISE_AND;
                    registers_data[instruction.dest] = values_bitwise_and(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .BITWISE_OR;
                    registers_data[instruction.dest] = values_bitwise_or(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .BITWISE_XOR;
                    registers_data[instruction.dest] = values_bitwise_xor(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .LEFT_SHIFT;
                    registers_data[instruction.dest] = values_left_shift(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .RIGHT_SHIFT;
                    registers_data[instruction.dest] = values_right_shift(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .UNSIGNED_RIGHT_SHIFT;
                    registers_data[instruction.dest] = values_unsigned_right_shift(vm, registers_data[instruction.arg1], registers_data[instruction.arg2]);
                    last_value                       = registers_data[instruction.dest];

                case .JUMP;
                    pc_pointer = instructions_pointer + instruction.imm;

                case .JUMP_IF_FALSE;
                    value  := *registers_data[instruction.arg1];
                    truthy := false;

                    if      value.type == .BOOLEAN truthy = value.boolean;
                    else if value.type == .NUMBER  truthy = value.number != 0 && value.number == value.number;
                    else                           truthy = is_truthy(value.*);

                    if !truthy pc_pointer = instructions_pointer + instruction.imm;

                case .JUMP_IF_TRUE;
                    value  := *registers_data[instruction.arg1];
                    truthy := false;

                    if      value.type == .BOOLEAN truthy = value.boolean;
                    else if value.type == .NUMBER  truthy = value.number != 0 && value.number == value.number;
                    else                           truthy = is_truthy(value.*);

                    if truthy pc_pointer = instructions_pointer + instruction.imm;

                case .JUMP_IF_NOT_NULLISH;
                    value := *registers_data[instruction.arg1];

                    if value.type != .UNDEFINED && value.type != .NULL pc_pointer = instructions_pointer + instruction.imm;

                case .MOVE;
                    registers_data[instruction.dest] = registers_data[instruction.arg1];
                    last_value = registers_data[instruction.dest];

                case .LOGICAL_NOT;
                    registers_data[instruction.dest].type    = .BOOLEAN;
                    registers_data[instruction.dest].boolean = !is_truthy(registers_data[instruction.arg1]);

                    last_value = registers_data[instruction.dest];

                case .UNARY_MINUS;
                    operand_value := registers_data[instruction.arg1];
                    primitive_value := to_primitive(vm, operand_value, .NUMBER);
                    if vm.has_exception break;

                    if primitive_value.type == .BIGINT {
                        registers_data[instruction.dest].type        = .BIGINT;
                        registers_data[instruction.dest].big_integer = big_int_negate(vm, primitive_value.big_integer);
                    } else {
                        number_value := abstract_to_number(vm, primitive_value);
                        if vm.has_exception break;
                        registers_data[instruction.dest].type   = .NUMBER;
                        registers_data[instruction.dest].number = -number_value;
                    }

                    last_value = registers_data[instruction.dest];

                case .UNARY_PLUS;
                    operand_value := registers_data[instruction.arg1];
                    number_value := abstract_to_number(vm, operand_value);
                    if vm.has_exception break;

                    registers_data[instruction.dest].type   = .NUMBER;
                    registers_data[instruction.dest].number = number_value;

                    last_value = registers_data[instruction.dest];

                case .TO_STRING;
                    operand_value := registers_data[instruction.arg1];
                    string_value := abstract_to_string(vm, operand_value);
                    if vm.has_exception break;

                    registers_data[instruction.dest].type = .STRING;
                    registers_data[instruction.dest].s    = string_value;

                    last_value = registers_data[instruction.dest];

                case .SET_PROTOTYPE;
                    target    := *registers_data[instruction.dest];
                    prototype := *registers_data[instruction.arg1];

                    if target.object {
                        if prototype.object {
                            target.object.prototype = prototype.object;
                            write_barrier_object(vm, target.object, prototype.object);
                        } else if prototype.type == .NULL {
                            target.object.prototype = null;
                        }
                    }

                case .SET_HOME_OBJECT;
                    method_value := registers_data[instruction.dest];
                    home_value := registers_data[instruction.arg1];
                    if method_value.type == .FUNCTION && method_value.object && (home_value.type == .OBJECT || home_value.type == .ARRAY || home_value.type == .FUNCTION || home_value.type == .NATIVE_FUNCTION) && home_value.object {
                        method_value.object.home_object = home_value.object;
                        write_barrier_object(vm, method_value.object, home_value.object);
                    }

                case .GET_PROTOTYPE;
                    if environment && environment.home_object {
                        prototype := environment.home_object.prototype;
                        if prototype {
                            registers_data[instruction.dest] = Value.{ type = .OBJECT, object = prototype };
                        } else {
                            registers_data[instruction.dest] = Value.{ type = .NULL };
                        }
                    } else {
                        target := *registers_data[instruction.arg1];
                        target_object := ifx target.type == .OBJECT || target.type == .ARRAY || target.type == .FUNCTION || target.type == .NATIVE_FUNCTION then target.object else null;
                        if target_object {
                            prototype := target_object.prototype;
                            if prototype && prototype.prototype && (target.type == .OBJECT || target.type == .ARRAY) {
                                prototype = prototype.prototype;
                            }
                            if prototype {
                                registers_data[instruction.dest] = Value.{ type = .OBJECT, object = prototype };
                            } else {
                                registers_data[instruction.dest] = Value.{ type = .NULL };
                            }
                        } else {
                            registers_data[instruction.dest] = Value.{ type = .NULL };
                        }
                    }
                case .PUSH_WITH;
                    value := registers_data[instruction.arg1];
                    if value.type == .NULL || value.type == .UNDEFINED {
                        throw_exception(vm, "TypeError: Cannot convert undefined or null to object");
                        break;
                    }
                    if value.type == .BOOLEAN || value.type == .NUMBER || value.type == .STRING || value.type == .BIGINT || value.type == .SYMBOL {
                        value = object_constructor(vm, .{}, .[value], false);
                        if vm.has_exception break;
                    }
                    array_add(*vm.with_objects, value.object);

                case .POP_WITH;
                    if vm.with_objects.count > initial_with_count vm.with_objects.count -= 1;

                case .WITH_LOAD;
                    property_name := vm.program.property_names[instruction.imm];
                    found_binding := false;
                    object_index := vm.with_objects.count - 1;
                    while object_index >= with_search_floor {
                        with_object := vm.with_objects[object_index];
                        if with_has_binding(vm, with_object, property_name) {
                            loaded_value := get_property_or_undefined(vm, with_object, property_name);
                            if vm.has_exception break;
                            registers_data[instruction.dest] = loaded_value;
                            registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = true };
                            last_value = loaded_value;
                            found_binding = true;
                            break;
                        }
                        if vm.has_exception break;
                        object_index -= 1;
                    }
                    if !found_binding && !vm.has_exception {
                        registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = false };
                    }

                case .WITH_RESOLVE;
                    property_name := vm.program.property_names[instruction.imm];
                    registers_data[instruction.dest] = .{ type = .UNDEFINED };
                    object_index := vm.with_objects.count - 1;
                    while object_index >= with_search_floor {
                        with_object := vm.with_objects[object_index];
                        if with_has_binding(vm, with_object, property_name) {
                            registers_data[instruction.dest] = .{ type = .OBJECT, object = with_object };
                            break;
                        }
                        if vm.has_exception break;
                        object_index -= 1;
                    }

                case .WITH_STORE;
                    holder := registers_data[instruction.dest];
                    if holder.type == .OBJECT && holder.object {
                        property_name := vm.program.property_names[instruction.imm];
                        set_object_property(vm, holder.object, property_name, registers_data[instruction.arg1]);
                        if vm.has_exception break;
                        registers_data[instruction.arg2] = .{ type = .BOOLEAN, boolean = true };
                        last_value = registers_data[instruction.arg1];
                    } else {
                        registers_data[instruction.arg2] = .{ type = .BOOLEAN, boolean = false };
                    }

                case .TO_PROPERTY_KEY;
                    raw_value := registers_data[instruction.arg1];
                    if raw_value.type == .SYMBOL {
                        registers_data[instruction.dest] = raw_value;
                    } else {
                        key_string := value_to_property_key(vm, raw_value);
                        if vm.has_exception break;
                        registers_data[instruction.dest] = .{ type = .STRING, s = allocate_string(vm, key_string) };
                    }
                    last_value = registers_data[instruction.dest];

                case .REQUIRE_OBJECT_COERCIBLE;
                    value_to_check := *registers_data[instruction.arg1];
                    if value_to_check.type == .UNDEFINED || value_to_check.type == .NULL {
                        throw_exception(vm, "TypeError: Cannot destructure 'undefined' or 'null'");
                        break;
                    }

                case .REQUIRE_ITERABLE;
                    value_to_check := *registers_data[instruction.arg1];
                    if value_to_check.type == .UNDEFINED || value_to_check.type == .NULL {
                        throw_exception(vm, "TypeError: Cannot destructure 'undefined' or 'null'");
                        break;
                    }
                    if value_to_check.type == .OBJECT && value_to_check.object && is_typed_array(value_to_check.object.kind) && is_typed_array_out_of_bounds(value_to_check.object) {
                        throw_exception(vm, "TypeError: TypedArray is out of bounds or detached");
                        break;
                    }

                case .SUPER_CALL;
                    print("Error: super is not implemented yet.\n");
                    return .{ type = .UNDEFINED };

                case .ADD_CONST;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *constants_data[instruction.imm];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type   = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number + value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_addition(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .SUB_CONST;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *constants_data[instruction.imm];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type   = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number - value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_subtraction(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .ADD_REG_REG;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER {
                        registers_data[instruction.dest].type   = .NUMBER;
                        registers_data[instruction.dest].number = value_1.number + value_2.number;
                    } else {
                        registers_data[instruction.dest] = values_addition(vm, value_1.*, value_2.*);

                        if vm.has_exception break;
                    }

                    last_value = registers_data[instruction.dest];

                case .JUMP_IF_LESS_THAN;
                    value_1 := *registers_data[instruction.arg1];
                    value_2 := *registers_data[instruction.arg2];

                    jump := false;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER jump = value_1.number < value_2.number;
                    else                                        jump = values_less_than(vm, value_1.*, value_2.*);

                    if jump pc_pointer = instructions_pointer + instruction.imm;

                case .INC_LOCAL;
                    v := *registers_data[instruction.imm];

                    if v.type == .NUMBER {
                        v.number += 1;
                    } else if v.type == .BIGINT {
                        one_big_integer := big_int_from_s64(vm, 1);
                        registers_data[instruction.imm] = .{ type = .BIGINT, big_integer = big_int_add(vm, v.big_integer, one_big_integer) };
                    } else {
                        one := Value.{ type = .NUMBER, number = 1 };

                        registers_data[instruction.imm] = values_addition(vm, v.*, one);
                    }

                    last_value = registers_data[instruction.imm];
                    sync_argument_local(function, registers_data, instruction.imm);

                case .DEC_LOCAL;
                    v := *registers_data[instruction.imm];

                    if v.type == .NUMBER {
                        v.number -= 1;
                    } else if v.type == .BIGINT {
                        one_big_integer := big_int_from_s64(vm, 1);
                        registers_data[instruction.imm] = .{ type = .BIGINT, big_integer = big_int_subtract(vm, v.big_integer, one_big_integer) };
                    } else {
                        one := Value.{ type = .NUMBER, number = 1 };

                        registers_data[instruction.imm] = values_subtraction(vm, v.*, one);
                    }

                    last_value = registers_data[instruction.imm];
                    sync_argument_local(function, registers_data, instruction.imm);

                case .ADD_LOCAL_LOCAL;
                    value_1 := *registers_data[instruction.dest];
                    value_2 := *registers_data[instruction.arg1];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER value_1.number += value_2.number;
                    else                                        registers_data[instruction.dest] = values_addition(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .SUB_LOCAL_LOCAL;
                    value_1 := *registers_data[instruction.dest];
                    value_2 := *registers_data[instruction.arg1];

                    if value_1.type == .NUMBER && value_2.type == .NUMBER value_1.number -= value_2.number;
                    else                                        registers_data[instruction.dest] = values_subtraction(vm, value_1.*, value_2.*);

                    last_value = registers_data[instruction.dest];

                case .JUMP_IF_LOCAL_LESS_THAN_CONST;
                    value_1 := *registers_data[instruction.dest];
                    value_2 := *constants_data[instruction.arg1];

                    jump := false;

                    if value_1.type == .NUMBER && value_2.type == .NUMBER jump = value_1.number < value_2.number;
                    else                                        jump = values_less_than(vm, value_1.*, value_2.*);

                    if jump pc_pointer = instructions_pointer + instruction.imm;

                case .TYPEOF;
                    type_name := "undefined";
                    value     := *registers_data[instruction.arg1];

                    if #complete value.type == {
                        case .UNDEFINED;       type_name = "undefined";
                        case .NULL;            type_name = "object";
                        case .NUMBER;          type_name = "number";
                        case .BOOLEAN;         type_name = "boolean";
                        case .STRING;          type_name = "string";
                        case .FUNCTION;        type_name = "function";
                        case .NATIVE_FUNCTION; type_name = "function";
                        case .OBJECT;
                            if value.object && value.object.kind == .PROXY && is_callable_value(vm, value.*) {
                                type_name = "function";
                            } else {
                                type_name = "object";
                            }
                        case .ARRAY;           type_name = "object";
                        case .GENERATOR;       type_name = "object";
                        case .SYMBOL;          type_name = "symbol";
                        case .BIGINT;          type_name = "bigint";
                        case .EMPTY;           type_name = "undefined";
                    }

                    registers_data[instruction.dest].type = .STRING;
                    registers_data[instruction.dest].s    = type_name;

                    last_value = registers_data[instruction.dest];

                case .THROW;
                    throw_exception(vm, registers_data[instruction.arg1]);

                    if generator && generator.kind == .ASYNC_EXECUTION {
                        promise_reject_inner(vm, generator.async_promise, registers_data[instruction.arg1]);
                        vm.has_exception = false;
                    }

                    if vm.has_exception break;

                    continue;

                case .YIELD;
                    if generator {
                        generator.generator_pc = cast(int)(pc_pointer - instructions_pointer);

                        vm.call_stack.count -= 1;
                        clean_up_frame_environments(vm, environment, base_environment);

                        try_stack.count = initial_try_count;

                        return registers_data[instruction.arg1];
                    }

                    return .{};

                case .AWAIT;
                    awaited_value := *registers_data[instruction.arg1];

                    awaited_promise: Value;

                    if awaited_value.type == .OBJECT && awaited_value.object && awaited_value.object.kind == .PROMISE {
                        awaited_promise = awaited_value.*;
                    } else {
                        awaited_promise = allocate_promise(vm);
                        promise_resolve_inner(vm, awaited_promise, awaited_value.*);
                    }

                    if generator && (generator.kind == .ASYNC_EXECUTION || (generator.kind == .GENERATOR && (function.flags & .ASYNC))) {
                        generator.generator_pc = cast(int)(pc_pointer - instructions_pointer);

                        resumer_object := allocate_object(vm);
                        while resumer_object.fields.count <= 2 array_add(*resumer_object.fields, .{});
                        resumer_object.fields[0] = .{ type = .OBJECT, object = generator };
                        write_barrier_object(vm, resumer_object, generator);
                        resumer_object.fields[1] = .{ type = .NUMBER, number = cast(float64) instruction.dest };

                        resumer_value := Value.{
                            type            = .NATIVE_FUNCTION,
                            native_function = async_resumer,
                            object          = resumer_object,
                        };

                        reject_resumer_object := allocate_object(vm);
                        while reject_resumer_object.fields.count <= 2 array_add(*reject_resumer_object.fields, .{});
                        reject_resumer_object.fields[0] = .{ type = .OBJECT, object = generator };
                        write_barrier_object(vm, reject_resumer_object, generator);
                        reject_resumer_object.fields[1] = .{ type = .NUMBER, number = cast(float64) instruction.dest };
                        reject_resumer_object.fields[2] = .{ type = .BOOLEAN, boolean = true };

                        reject_resumer_value := Value.{
                            type            = .NATIVE_FUNCTION,
                            native_function = async_resumer,
                            object          = reject_resumer_object,
                        };

                        promise_then(vm, awaited_promise, .[resumer_value, reject_resumer_value], false);

                        vm.call_stack.count -= 1;
                        clean_up_frame_environments(vm, environment, base_environment);
                        return .{};
                    }

                    vm.call_stack.count -= 1;
                    clean_up_frame_environments(vm, environment, base_environment);
                    return .{};

                case .IMPORT;
                    source_path := vm.program.constants[instruction.imm].s;

                    found := false;
                    for vm.loaded_modules if it.path == source_path {
                        registers_data[instruction.dest] = it.exports;
                        found                            = true;

                        break;
                    }

                    if !found {
                        content, success := read_entire_file(source_path);

                        if !success {
                            throw_exception(vm, tprint("Could not load module: %", source_path));
                        } else {
                            defer free(content);

                            module_function: *Bytecode_Function;
                            {
                                push_allocator(temp);

                                error, error_message, tokens := tokenize(content);

                                if error {
                                    throw_exception(vm, allocate_string(vm, error_message));

                                    return .{};
                                }

                                ast := build_ast(content, tokens);

                                if ast.has_error {
                                    throw_exception(vm, allocate_string(vm, ast.error_message));

                                    return .{};
                                }

                                {
                                    push_allocator(vm.program.functions.allocator);
                                    module_function = generate_module_bytecode(ast, vm.program, source_path);
                                }

                                if vm.program.has_error {
                                    throw_exception(vm, allocate_string(vm, vm.program.error_message));

                                    return .{};
                                }
                            }

                            old_realm := vm.current_realm;

                            vm.current_realm         = New(Realm);
                            vm.current_realm.globals = NewArray(vm.program.globals.count, Value);
                            for global_index: 0..vm.current_realm.globals.count-1 {
                                is_declared := global_index < vm.program.declared_globals.count && vm.program.declared_globals[global_index];
                                vm.current_realm.globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
                            }

                            array_add(*vm.realms, vm.current_realm);

                            init_common_vm_globals(vm);

                            old_exports := vm.current_exports;

                            vm.current_exports = allocate_object(vm);

                            execute_function(vm, module_function);

                            module_exports := Value.{
                                type   = .OBJECT,
                                object = vm.current_exports,
                            };

                            entry := Module_Entry.{
                                path    = copy_string(source_path),
                                exports = module_exports,
                            };

                            array_add(*vm.loaded_modules, entry);

                            registers_data[instruction.dest] = module_exports;

                            vm.current_exports = old_exports;
                            vm.current_realm   = old_realm;

                            globals_data = vm.current_realm.globals.data;
                        }
                    }

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .DYNAMIC_IMPORT;
                    source_path_value := *registers_data[instruction.arg1];
                    if source_path_value.type != .STRING {
                        throw_exception(vm, "Dynamic import requires a string argument.");
                        break;
                    }
                    source_path := source_path_value.s;

                    import_promise := promise_constructor(vm, .{}, .[], true);
                    registers_data[instruction.dest] = import_promise;

                    found := false;
                    for vm.loaded_modules if it.path == source_path {
                        promise_resolve_inner(vm, import_promise, it.exports);
                        found = true;
                        break;
                    }

                    if !found {
                        content, success := read_entire_file(source_path);

                        if !success {
                            promise_reject_inner(vm, import_promise, .{ type = .STRING, s = allocate_string(vm, tprint("Could not load module: %", source_path)) });
                        } else {
                            defer free(content);

                            module_function: *Bytecode_Function;
                            {
                                push_allocator(temp);
                                error, error_message, tokens := tokenize(content);
                                if error {
                                    promise_reject_inner(vm, import_promise, .{ type = .STRING, s = allocate_string(vm, error_message) });
                                    continue;
                                }

                                ast := build_ast(content, tokens);
                                if ast.has_error {
                                    promise_reject_inner(vm, import_promise, .{ type = .STRING, s = allocate_string(vm, ast.error_message) });
                                    continue;
                                }

                                {
                                    push_allocator(vm.program.functions.allocator);
                                    module_function = generate_module_bytecode(ast, vm.program, source_path);
                                }

                                if vm.program.has_error {
                                    promise_reject_inner(vm, import_promise, .{ type = .STRING, s = allocate_string(vm, vm.program.error_message) });
                                    continue;
                                }
                            }

                            old_realm := vm.current_realm;
                            vm.current_realm         = New(Realm);
                            vm.current_realm.globals = NewArray(vm.program.globals.count, Value);
                            for global_index: 0..vm.current_realm.globals.count-1 {
                                is_declared := global_index < vm.program.declared_globals.count && vm.program.declared_globals[global_index];
                                vm.current_realm.globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
                            }
                            array_add(*vm.realms, vm.current_realm);
                            init_common_vm_globals(vm);

                            old_exports := vm.current_exports;
                            vm.current_exports = allocate_object(vm);

                            module_result := execute_function(vm, module_function);

                            module_exports := Value.{
                                type   = .OBJECT,
                                object = vm.current_exports,
                            };

                            entry := Module_Entry.{
                                path    = copy_string(source_path),
                                exports = module_exports,

                            };
                            array_add(*vm.loaded_modules, entry);

                            promise_resolve_inner(vm, import_promise, module_exports);

                            vm.current_exports = old_exports;
                            vm.current_realm   = old_realm;

                            globals_data = vm.current_realm.globals.data;
                        }
                    }

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .EXPORT;
                    if !vm.current_exports vm.current_exports = allocate_object(vm);

                    if instruction.imm == -2 {
                        other_module := *registers_data[instruction.arg1];

                        if other_module.type == .OBJECT {
                            object := other_module.object;

                            if object.shape {
                                for object.shape.property_names {
                                    if it == "default" continue;

                                    if it_index < object.fields.count {
                                        value := object.fields[it_index];

                                        if value.type != .UNDEFINED set_object_property(vm, vm.current_exports, it, value);
                                    }
                                }
                            }
                        }
                    } else {
                        property_name: string;

                        if instruction.imm == -1 property_name = "default";
                        else                     property_name = vm.program.property_names[instruction.imm];

                        set_object_property(vm, vm.current_exports, property_name, registers_data[instruction.arg1]);
                    }

                    last_value = registers_data[instruction.arg1];

                case .TRY_CONTEXT;
                    try_context := Try_Context.{
                        catch_pc  = cast(int) instruction.imm,
                        catch_reg = instruction.arg1,
                        with_stack_count = vm.with_objects.count,
                    };

                    array_add(try_stack, try_context);

                case .POP_TRY_CONTEXT;
                    if try_stack.count > initial_try_count try_stack.count -= 1;

                case .GET_KEYS;
                    argument := registers_data[instruction.arg1];

                    result := allocate_object(vm);
                    result.kind      = .ARRAY;
                    result.prototype = vm.array_prototype;

                    if argument.type == .OBJECT || argument.type == .ARRAY || argument.type == .STRING || argument.type == .FUNCTION || argument.type == .NATIVE_FUNCTION || argument.type == .GENERATOR {
                        seen_keys: Table(string, bool);
                        seen_keys.allocator = temp;

                        if argument.type == .STRING {
                            for 0..argument.s.count-1 {
                                key := allocate_string(vm, tprint("%", it));
                                value := Value.{ type = .STRING, s = key };
                                array_add(*result.elements, value);
                                table_add(*seen_keys, key, true);
                            }
                        }

                        curr_obj := ifx argument.type == .GENERATOR then argument.generator_object else argument.object;
                        while curr_obj {
                            for curr_obj.elements {
                                if it.type == .EMPTY continue;
                                if curr_obj.shape && curr_obj.shape.has_attributes {
                                    found_enum_attr, enum_attr_val := lookup_property(vm, curr_obj, make_attr_name("attr_enumerable_", tprint("%", it_index)));
                                    if found_enum_attr && enum_attr_val.type == .BOOLEAN && !enum_attr_val.boolean continue;
                                }
                                key := allocate_string(vm, tprint("%", it_index));
                                if !table_contains(*seen_keys, key) {
                                    value := Value.{ type = .STRING, s = key };
                                    array_add(*result.elements, value);
                                    table_add(*seen_keys, key, true);
                                }
                            }

                            if curr_obj.shape {
                                for curr_obj.shape.property_names {
                                    if starts_with(it, "@@") || starts_with(it, "attr_") continue;
                                    prop_name := it;
                                    if curr_obj.shape.has_accessors {
                                        if ends_with(it, "__getter__") {
                                            prop_name = slice(it, 0, it.count - 10);
                                        } else if ends_with(it, "__setter__") {
                                            prop_name = slice(it, 0, it.count - 10);
                                        }
                                    }
                                    if it_index >= curr_obj.fields.count continue;
                                    if curr_obj.fields[it_index].type == .EMPTY continue;

                                    is_enum := true;
                                    if prop_name == "cause" || prop_name == "message" || prop_name == "name" || prop_name == "length" || prop_name == "prototype" || prop_name == "constructor" || curr_obj.kind == .GLOBAL_PROXY {
                                        is_enum = false;
                                    }
                                    if curr_obj.shape && curr_obj.shape.has_attributes {
                                        found_enum_attr, enum_attr_val := lookup_property(vm, curr_obj, make_attr_name("attr_enumerable_", prop_name));
                                        if found_enum_attr && enum_attr_val.type == .BOOLEAN {
                                            is_enum = enum_attr_val.boolean;
                                        }
                                    }
                                    if !is_enum continue;

                                    if !table_contains(*seen_keys, prop_name) {
                                        value := Value.{ type = .STRING, s = prop_name };
                                        array_add(*result.elements, value);
                                        table_add(*seen_keys, prop_name, true);
                                    }
                                }
                            }

                            if curr_obj.kind == .GLOBAL_PROXY {
                                target_realm := ifx curr_obj.realm then curr_obj.realm else vm.current_realm;
                                for global_index: 0..target_realm.globals.count - 1 {
                                    if target_realm.globals[global_index].type == .EMPTY continue;
                                    if global_index >= vm.program.globals.count continue;
                                    global_name := vm.program.globals[global_index];
                                    _, is_enumerable, _ := get_global_property_attributes(vm, curr_obj, global_name);
                                    if is_enumerable && !table_contains(*seen_keys, global_name) {
                                        value := Value.{ type = .STRING, s = global_name };
                                        array_add(*result.elements, value);
                                        table_add(*seen_keys, global_name, true);
                                    }
                                }
                            }

                            curr_obj = curr_obj.prototype;
                        }
                    }

                    registers_data[instruction.dest] = .{ type = .OBJECT, object = result };

                case .ITERATOR_NEXT;
                    iterable := *registers_data[instruction.arg1];
                    index_reg := *registers_data[instruction.arg2];

                    if (iterable.type == .ARRAY || (iterable.type == .OBJECT && iterable.object.kind == .ARRAY)) && iterable.object {
                        object := iterable.object;
                        index  := cast(int) index_reg.number;

                        if index < object.elements.count {
                            registers_data[instruction.dest] = object.elements[index];
                            index_reg.number += 1.0;
                        } else {
                            pc_pointer = instructions_pointer + instruction.imm;
                        }
                    } else if iterable.type == .OBJECT && iterable.object && is_typed_array(iterable.object.kind) {
                        object := iterable.object;
                        if is_typed_array_out_of_bounds(object) {
                            throw_exception(vm, "TypeError: TypedArray is out of bounds or detached");
                            break;
                        }
                        index  := cast(int) index_reg.number;

                        if index < get_typed_array_length(object) {
                            registers_data[instruction.dest] = get_typed_array_value(vm, object, index);
                            index_reg.number += 1.0;
                        } else {
                            pc_pointer = instructions_pointer + instruction.imm;
                        }
                    } else {
                        pc_pointer = instructions_pointer + instruction.imm;
                    }

                    last_value = registers_data[instruction.dest];

                case .ITERATOR_CLOSE;
                    iterable := *registers_data[instruction.arg1];

                    if (iterable.type == .ARRAY || (iterable.type == .OBJECT && iterable.object.kind == .ARRAY)) && iterable.object {
                        iterable.object.primitive_value = .{ type = .NUMBER, number = 0.0 };
                    }

                case .ARRAY_APPEND;
                    array_value := *registers_data[instruction.arg1];
                    iterable    := *registers_data[instruction.arg2];

                    if (array_value.type == .ARRAY || (array_value.type == .OBJECT && array_value.object.kind == .ARRAY)) && array_value.object {
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        append_iterable_to_array(vm, array_value.object, iterable.*);
                        constants_data = vm.program.constants.data;
                        globals_data   = vm.current_realm.globals.data;
                        if vm.has_exception break;
                    }

                case .OBJECT_SPREAD;
                    destination_object := registers_data[instruction.dest].object;
                    source_value       := *registers_data[instruction.arg1];

                    if destination_object {
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        copy_data_properties(vm, destination_object, source_value.*);
                        constants_data = vm.program.constants.data;
                        globals_data   = vm.current_realm.globals.data;
                        if vm.has_exception break;
                    }

                case .ARRAY_PUSH;
                    array_value := *registers_data[instruction.arg1];

                    if (array_value.type == .ARRAY || (array_value.type == .OBJECT && array_value.object.kind == .ARRAY)) && array_value.object {
                        array_add(*array_value.object.elements, registers_data[instruction.arg2]);
                        write_barrier(vm, array_value.object, registers_data[instruction.arg2]);
                    }

                case .NEW_CALL_APPLY;
                    callee          := registers_data[instruction.arg1];
                    arguments_array := *registers_data[instruction.arg2];

                    if arguments_array.type == .ARRAY && arguments_array.object {
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        result := call_value(vm, .{}, callee, arguments_array.object.elements, true);
                        constants_data = vm.program.constants.data;
                        globals_data   = vm.current_realm.globals.data;

                        registers_data[instruction.dest] = result;

                        last_value = result;
                    }

                case .CALL_APPLY;
                    callee          := registers_data[instruction.arg1];
                    this_value      := ifx instruction.arg2 == 65535 Value.{} else registers_data[instruction.arg2];
                    arguments_array := *registers_data[instruction.imm];

                    if arguments_array.type == .ARRAY && arguments_array.object {
                        vm.current_function = function;
                        vm.current_pc       = pc_pointer;
                        result := call_value(vm, this_value, callee, arguments_array.object.elements, false);
                        constants_data = vm.program.constants.data;
                        globals_data   = vm.current_realm.globals.data;

                        registers_data[instruction.dest] = result;

                        last_value = result;
                    }

                case .ARRAY_SLICE;
                    destination_register := instruction.dest;
                    source_value         := *registers_data[instruction.arg1];
                    start_index          := instruction.imm;

                    if (source_value.type == .ARRAY || (source_value.type == .OBJECT && source_value.object.kind == .ARRAY)) && source_value.object {
                        source_object := source_value.object;

                        new_object      := allocate_object(vm);
                        new_object.kind  = .ARRAY;

                        if start_index < source_object.elements.count {
                            for start_index..source_object.elements.count - 1 {
                                array_add(*new_object.elements, source_object.elements[it]);
                                write_barrier(vm, new_object, source_object.elements[it]);
                            }
                        }

                        registers_data[destination_register].type   = .ARRAY;
                        registers_data[destination_register].object = new_object;
                    } else {
                        registers_data[destination_register].type        = .ARRAY;
                        registers_data[destination_register].object      = allocate_object(vm);
                        registers_data[destination_register].object.kind = .ARRAY;
                    }

                case .NEW_ITERATION_ENV;
                    new_environment := allocate_environment(vm);
                    new_environment.parent      = environment;
                    new_environment.this_value  = environment.this_value;
                    new_environment.home_object = environment.home_object;
                    new_environment.new_target  = environment.new_target;
                    new_environment.is_captured = false;
                    src_registers := ifx (generator && environment == base_environment) generator.generator_registers else environment.values;
                    if src_registers.count > 0 {
                        array_resize(*new_environment.values, src_registers.count);
                        for index: 0..src_registers.count-1 new_environment.values[index] = src_registers[index];
                    }
                    environment = new_environment;
                    registers_data = environment.values.data;

                case .POP_ENV;
                    if environment != base_environment && environment.parent {
                        previous_environment := environment.parent;
                        if environment.is_captured {
                            environment.next = vm.gc.environments;
                            if vm.gc.environments vm.gc.environments.previous = environment;
                            environment.previous = null;
                            vm.gc.environments       = environment;
                            vm.gc.environment_count += 1;
                        } else {
                            environment.next               = vm.gc.environment_pool;
                            environment.previous           = null;
                            vm.gc.environment_pool = environment;
                        }

                        dest_registers := ifx (generator && previous_environment == base_environment) generator.generator_registers else previous_environment.values;
                        if dest_registers.count > 0 && environment.values.count > 0 {
                            for index: 0..min(dest_registers.count-1, environment.values.count-1) dest_registers[index] = environment.values[index];
                        }
                        environment = previous_environment;
                    }
                    registers_data = ifx (generator && environment == base_environment) generator.generator_registers.data else environment.values.data;

                case .DIRECT_EVAL;
                    callee := *registers_data[instruction.arg1];
                    info_index := instruction.arg2;
                    arguments_count := instruction.imm & 0xFFFF;
                    first_argument_register := instruction.imm >> 16;

                    final_arguments: [] Value;
                    final_arguments.data = *registers_data[first_argument_register];
                    final_arguments.count = arguments_count;

                    vm.current_function = function;
                    vm.current_pc = pc_pointer;
                    if callee.type == .NATIVE_FUNCTION && callee.native_function == eval_stub {
                        registers_data[instruction.dest] = perform_direct_eval(vm, environment, info_index, final_arguments);
                    } else {
                        registers_data[instruction.dest] = call_value(vm, .{}, callee.*, final_arguments, false);
                    }
                    constants_data = vm.program.constants.data;
                    globals_data = vm.current_realm.globals.data;

                    if vm.has_exception break;

                    last_value = registers_data[instruction.dest];

                case .EVAL_SCOPE_LOAD;
                    property_name := vm.program.property_names[instruction.imm];
                    max_depth := cast(int) instruction.arg2;
                    found_in_eval_scope := false;
                    current_environment := environment;
                    depth := 0;
                    while current_environment != null && depth < max_depth {
                        if current_environment.eval_scope {
                            found_property, property_value := lookup_property(vm, current_environment.eval_scope, property_name);
                            if found_property {
                                registers_data[instruction.dest] = property_value;
                                registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = true };
                                last_value = property_value;
                                found_in_eval_scope = true;
                                break;
                            }
                        }
                        current_environment = current_environment.parent;
                        depth += 1;
                    }
                    if !found_in_eval_scope {
                        registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = false };
                    }

                case .EVAL_SCOPE_STORE;
                    property_name := vm.program.property_names[instruction.imm];
                    stored_in_eval_scope := false;
                    current_environment := environment;
                    while current_environment != null {
                        if current_environment.eval_scope {
                            found_property, _ := lookup_property(vm, current_environment.eval_scope, property_name);
                            if found_property {
                                set_own_property(vm, current_environment.eval_scope, property_name, registers_data[instruction.arg1]);
                                registers_data[instruction.arg2] = .{ type = .BOOLEAN, boolean = true };
                                last_value = registers_data[instruction.arg1];
                                stored_in_eval_scope = true;
                                break;
                            }
                        }
                        current_environment = current_environment.parent;
                    }
                    if !stored_in_eval_scope {
                        registers_data[instruction.arg2] = .{ type = .BOOLEAN, boolean = false };
                    }

                case .EVAL_SCOPE_DEFINE;
                    property_name := vm.program.property_names[instruction.imm];
                    target_environment := ifx environment.parent then environment.parent else environment;
                    if !target_environment.eval_scope {
                        target_environment.eval_scope = allocate_object(vm);
                    }
                    set_own_property(vm, target_environment.eval_scope, property_name, registers_data[instruction.arg1]);
                    last_value = registers_data[instruction.arg1];

                case .EVAL_SCOPE_DELETE;
                    property_name := vm.program.property_names[instruction.imm];
                    handled := false;
                    current_environment := environment;
                    while current_environment != null {
                        if current_environment.eval_scope {
                            found_property, _ := lookup_property(vm, current_environment.eval_scope, property_name);
                            if found_property {
                                deleted := delete_property(vm, current_environment.eval_scope, property_name);
                                registers_data[instruction.dest] = .{ type = .BOOLEAN, boolean = deleted };
                                registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = true };
                                last_value = registers_data[instruction.dest];
                                handled = true;
                                break;
                            }
                        }
                        current_environment = current_environment.parent;
                    }
                    if !handled {
                        registers_data[instruction.arg1] = .{ type = .BOOLEAN, boolean = false };
                    }

                case .GENERATOR_START;
                    if generator {
                        generator.generator_pc = cast(int) (pc_pointer - instructions_pointer);
                        vm.call_stack.count -= 1;
                        clean_up_frame_environments(vm, environment, base_environment);
                        try_stack.count = initial_try_count;
                        vm.with_objects.count = initial_with_count;
                        return .{ type = .UNDEFINED };
                    }

                case .LOAD_NEW_TARGET;
                    registers_data[instruction.dest] = environment.new_target;
                    last_value                       = registers_data[instruction.dest];
            }
        }

        if needs_frame_init continue;

        if vm.has_exception {
            if !vm.has_stack_trace {
                generate_stack_trace(vm, function, pc_pointer);
                vm.has_stack_trace = true;
            }

            if try_stack.count > initial_try_count {
                try_context := try_stack.data[try_stack.count - 1];
                try_stack.count -= 1;
                vm.with_objects.count = try_context.with_stack_count;
                pc_pointer = instructions_pointer + try_context.catch_pc;
                if try_context.catch_reg != 65535 registers_data[try_context.catch_reg] = vm.exception;
                vm.has_exception = false;
                vm.has_stack_trace = false;
                vm.stack_trace = "";
                vm.exception     = .{};
                continue;
            } else {
                vm.call_stack.count -= 1;
                clean_up_frame_environments(vm, environment, base_environment);

                if vm.call_frames.count == start_frame_count {
                    try_stack.count = initial_try_count;
                    vm.with_objects.count = initial_with_count;
                    return .{};
                } else {
                    try_stack.count = initial_try_count;
                    vm.with_objects.count = initial_with_count;
                    vm.call_frames.count -= 1;
                    frame := *vm.call_frames.data[vm.call_frames.count];

                    function             = frame.function;
                    vm.current_function  = function;
                    environment                  = frame.environment;
                    base_environment     = frame.environment;
                    registers            = frame.registers;
                    registers_data       = frame.registers_data;
                    try_stack            = *vm.try_context_stack;
                    initial_try_count    = frame.initial_try_count;
                    initial_with_count   = frame.initial_with_count;
                    with_search_floor    = frame.with_search_floor;
                    constants_data       = vm.program.constants.data;
                    instructions_pointer = frame.instructions_pointer;
                    pc_pointer           = frame.pc_pointer;
                    pc_end               = frame.pc_end;
                    if frame.realm vm.current_realm = frame.realm;
                    globals_data         = vm.current_realm.globals.data;
                    generator            = frame.generator;

                    needs_frame_init = false;
                    continue;
                }
            }
        } else if pc_pointer >= pc_end {
            if generator generator.generator_closed = true;

            vm.call_stack.count -= 1;
            clean_up_frame_environments(vm, environment, base_environment);

            return_value := ifx (function.flags & (.TOP_LEVEL | .EVAL_CODE)) then last_value else Value.{ type = .UNDEFINED };

            if vm.call_frames.count == start_frame_count {
                try_stack.count = initial_try_count;
                vm.with_objects.count = initial_with_count;
                return return_value;
            } else {
                try_stack.count = initial_try_count;
                vm.with_objects.count = initial_with_count;
                vm.call_frames.count -= 1;
                frame := *vm.call_frames.data[vm.call_frames.count];

                function             = frame.function;
                vm.current_function  = function;
                environment                  = frame.environment;
                base_environment     = frame.environment;
                registers            = frame.registers;
                registers_data       = frame.registers_data;
                try_stack            = *vm.try_context_stack;
                initial_try_count    = frame.initial_try_count;
                initial_with_count   = frame.initial_with_count;
                with_search_floor    = frame.with_search_floor;
                constants_data       = vm.program.constants.data;
                instructions_pointer = frame.instructions_pointer;
                pc_pointer           = frame.pc_pointer;
                pc_end               = frame.pc_end;
                if frame.realm vm.current_realm = frame.realm;
                globals_data         = vm.current_realm.globals.data;
                generator            = frame.generator;

                registers_data[frame.dest_register] = return_value;
                last_value = return_value;
                needs_frame_init = false;
                continue;
            }
        }
    }

    return last_value;
}

perform_direct_eval :: (vm: *Vm, caller_environment: *Environment, info_index: u16, arguments: [] Value) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };
    if arguments[0].type != .STRING return arguments[0];

    info := *vm.program.direct_eval_infos[info_index];
    code := arguments[0].s;

    has_error: bool;
    error_message: string;
    old_globals_count := vm.program.globals.count;
    eval_function: *Bytecode_Function;
    eval_is_strict := info.is_strict;
    function_names: [..] string;
    function_names.allocator = context.default_allocator;
    defer {
        for name: function_names if name.data free(name.data);
        array_free(function_names);
    }

    var_names: [..] string;
    var_names.allocator = context.default_allocator;
    defer {
        for name: var_names if name.data free(name.data);
        array_free(var_names);
    }

    {
        state := get_temporary_storage_mark();
        defer set_temporary_storage_mark(state);

        tokens: [] Token;
        ast: *Ast_Program;
        {
            push_allocator(temp);
            has_error, error_message, tokens = tokenize(code);
            if !has_error {
                ast = build_ast(code, tokens, is_strict = info.is_strict, allow_module_declarations = false, allow_new_target = info.allow_new_target, allow_super_property = info.allow_super_property, allow_super_call = info.allow_super_call);
                if ast.has_error {
                    has_error = true;
                    error_message = ast.error_message;
                }
            }
        }

        if has_error {
            throw_exception(vm, tprint("SyntaxError: %", error_message));
            return .{};
        }

        eval_is_strict = info.is_strict || has_strict_directive(ast.statements);

        temp_var_names: [..] string;
        temp_var_names.allocator = temp;
        collect_var_declared_names(ast.statements, *temp_var_names);

        if !eval_is_strict {
            if info.is_in_parameter_initializer {
                for var_name: temp_var_names {
                    for parameter_name: info.parameter_names {
                        if var_name == parameter_name {
                            throw_exception(vm, tprint("SyntaxError: Identifier '%' has already been declared", var_name));
                            return .{};
                        }
                    }
                }
            }
            for var_name: temp_var_names {
                for lexical_name: info.lexical_names {
                    if var_name == lexical_name {
                        throw_exception(vm, tprint("SyntaxError: Identifier '%' has already been declared", var_name));
                        return .{};
                    }
                }
            }
        }

        if !eval_is_strict && info.is_top_level {
            if !validate_global_eval_declarations(vm, ast.statements) return .{};
        }

        for < statement: ast.statements {
            if statement && statement.kind == .FUNCTION_DECLARATION {
                function_declaration := cast(*Ast_Function_Declaration) statement;
                if function_declaration.identifier {
                    function_name := function_declaration.identifier.name;
                    already_added := false;
                    for existing_name: function_names {
                        if existing_name == function_name {
                            already_added = true;
                            break;
                        }
                    }
                    if !already_added {
                        array_add(*function_names, copy_string(function_name,, context.default_allocator));
                    }
                }
            }
        }

        for var_name: temp_var_names {
            array_add(*var_names, copy_string(var_name,, context.default_allocator));
        }

        {
            push_allocator(context.default_allocator);
            eval_function = generate_eval_bytecode(ast, vm.program, info, is_strict = eval_is_strict);
        }
    }

    if vm.program.globals.count > old_globals_count {
        for realm: vm.realms {
            if realm.globals.count < vm.program.globals.count {
                old_count := realm.globals.count;
                new_count := vm.program.globals.count;
                new_globals: [] Value;
                {
                    push_allocator(context.default_allocator);
                    new_globals = NewArray(new_count, Value);
                }
                memcpy(new_globals.data, realm.globals.data, old_count * size_of(Value));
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

    if vm.program.has_error {
        throw_exception(vm, tprint("SyntaxError: %", vm.program.error_message));
        vm.program.has_error = false;
        vm.program.error_message = "";
        return .{};
    }

    if !eval_function return .{ type = .UNDEFINED };

    if !eval_is_strict && info.is_top_level {
        instantiate_global_eval_bindings(vm, function_names, var_names);
    }

    if !eval_is_strict && !info.is_top_level && var_names.count > 0 {
        if !caller_environment.eval_scope {
            caller_environment.eval_scope = allocate_object(vm);
        }
        for var_name: var_names {
            in_caller_locals := false;
            for local_name, local_index: info.local_names {
                if local_name == var_name && info.local_levels[local_index] == info.var_env_level {
                    in_caller_locals = true;
                    break;
                }
            }
            if in_caller_locals continue;
            already_exists, _ := lookup_property(vm, caller_environment.eval_scope, var_name);
            if !already_exists {
                set_own_property(vm, caller_environment.eval_scope, copy_string(var_name,, context.default_allocator), .{ type = .UNDEFINED });
            }
        }
    }

    result := execute_function(vm, eval_function, .[], caller_environment.this_value, null, caller_environment, .{}, info.with_depth);
    return result;
}

can_declare_global_function :: (vm: *Vm, global_object: *Gc_Object, name: string) -> bool {
    if name == "NaN" || name == "Infinity" || name == "undefined" {
        return false;
    }

    if global_has_own_property(vm, global_object, name) {
        writable, enumerable, configurable := get_global_property_attributes(vm, global_object, name);
        if configurable return true;

        if global_object && global_object.shape && global_object.shape.has_accessors {
            getter_offset := table_find_pointer(*global_object.shape.property_offsets, tprint("%__getter__", name));
            if getter_offset && getter_offset.* < global_object.fields.count && global_object.fields[getter_offset.*].type != .EMPTY {
                return false;
            }
            setter_offset := table_find_pointer(*global_object.shape.property_offsets, tprint("%__setter__", name));
            if setter_offset && setter_offset.* < global_object.fields.count && global_object.fields[setter_offset.*].type != .EMPTY {
                return false;
            }
        }

        return writable && enumerable;
    }

    return !(global_object && global_object.is_non_extensible);
}

can_declare_global_var :: (vm: *Vm, global_object: *Gc_Object, name: string) -> bool {
    if global_has_own_property(vm, global_object, name) return true;
    return !(global_object && global_object.is_non_extensible);
}

instantiate_global_eval_bindings :: (vm: *Vm, function_names: [] string, var_names: [] string) {
    global_object := get_global_object(vm);

    for function_name: function_names {
        has_existing := global_has_own_property(vm, global_object, function_name);
        _, _, is_configurable := get_global_property_attributes(vm, global_object, function_name);
        if !has_existing || is_configurable {
            clear_global_property_attributes(vm, global_object, function_name);
            set_global_property_attributes(vm, global_object, function_name, writable = true, enumerable = true, configurable = true);
        }
    }

    for var_name: var_names {
        is_function_name := false;
        for function_name: function_names {
            if function_name == var_name {
                is_function_name = true;
                break;
            }
        }
        if is_function_name continue;
        if !global_has_own_property(vm, global_object, var_name) {
            global_index := get_or_add_global_index(vm, var_name);
            vm.current_realm.globals[global_index] = .{ type = .UNDEFINED };
            set_global_property_attributes(vm, global_object, var_name, writable = true, enumerable = true, configurable = true);
        }
    }
}

validate_global_eval_declarations :: (vm: *Vm, statements: [] *Ast_Node) -> bool {
    global_object := get_global_object(vm);
    var_names: [..] string;
    var_names.allocator = temp;
    collect_var_declared_names(statements, *var_names);

    for var_name: var_names {
        if global_has_lexical_declaration(vm, var_name) {
            throw_exception(vm, tprint("SyntaxError: Identifier '%' has already been declared", var_name));
            return false;
        }
    }

    declared_function_names: [..] string;
    declared_function_names.allocator = temp;

    for < statement: statements {
        if statement && statement.kind == .FUNCTION_DECLARATION {
            function_declaration := cast(*Ast_Function_Declaration) statement;
            if function_declaration.identifier {
                function_name := function_declaration.identifier.name;
                already_checked := false;
                for existing_name: declared_function_names {
                    if existing_name == function_name {
                        already_checked = true;
                        break;
                    }
                }
                if already_checked continue;
                array_add(*declared_function_names, function_name);
                if !can_declare_global_function(vm, global_object, function_name) {
                    throw_exception(vm, tprint("TypeError: Cannot redefine property: %", function_name));
                    return false;
                }
            }
        }
    }

    for var_name: var_names {
        is_function_name := false;
        for function_name: declared_function_names {
            if function_name == var_name {
                is_function_name = true;
                break;
            }
        }
        if is_function_name continue;
        if !can_declare_global_var(vm, global_object, var_name) {
            throw_exception(vm, tprint("TypeError: Cannot define property %, object is not extensible", var_name));
            return false;
        }
    }

    return true;
}

eval_stub :: (vm: *Vm, this: Value, arguments: [] Value, is_new: bool) -> Value {
    if arguments.count == 0 return .{ type = .UNDEFINED };
    if arguments[0].type != .STRING return arguments[0];

    eval_realm := vm.current_realm;
    if this.type == .OBJECT && this.object && this.object.realm {
        eval_realm = this.object.realm;
    }

    old_realm := vm.current_realm;
    vm.current_realm = eval_realm;
    defer vm.current_realm = old_realm;

    code := arguments[0].s;

    has_error: bool;
    error_message: string;
    old_globals_count := vm.program.globals.count;
    eval_func: *Bytecode_Function;
    eval_is_strict := false;
    function_names: [..] string;
    function_names.allocator = context.default_allocator;
    defer {
        for name: function_names if name.data free(name.data);
        array_free(function_names);
    }
    var_names: [..] string;
    var_names.allocator = context.default_allocator;
    defer {
        for name: var_names if name.data free(name.data);
        array_free(var_names);
    }
    {
        state := get_temporary_storage_mark();
        defer set_temporary_storage_mark(state);

        tokens: [] Token;
        ast: *Ast_Program;
        {
            push_allocator(temp);
            has_error, error_message, tokens = tokenize(code);
            if !has_error {
                ast = build_ast(code, tokens, is_strict = false, allow_module_declarations = false, allow_new_target = false, allow_super_property = false, allow_super_call = false);
                if ast.has_error {
                    has_error = true;
                    error_message = ast.error_message;
                }
            }
        }

        if !has_error {
            eval_is_strict = has_strict_directive(ast.statements);
            if !eval_is_strict {
                if !validate_global_eval_declarations(vm, ast.statements) return .{};

                for < statement: ast.statements {
                    if statement && statement.kind == .FUNCTION_DECLARATION {
                        function_declaration := cast(*Ast_Function_Declaration) statement;
                        if function_declaration.identifier {
                            function_name := function_declaration.identifier.name;
                            already_added := false;
                            for existing_name: function_names {
                                if existing_name == function_name {
                                    already_added = true;
                                    break;
                                }
                            }
                            if !already_added {
                                array_add(*function_names, copy_string(function_name,, context.default_allocator));
                            }
                        }
                    }
                }

                temp_var_names: [..] string;
                temp_var_names.allocator = temp;
                collect_var_declared_names(ast.statements, *temp_var_names);
                for var_name: temp_var_names {
                    array_add(*var_names, copy_string(var_name,, context.default_allocator));
                }
            }
            push_allocator(context.default_allocator);
            eval_func = generate_module_bytecode(ast, vm.program, "eval", is_strict = eval_is_strict, track_completion = true);
        }
    }

    if has_error {
        throw_exception(vm, tprint("SyntaxError: %", error_message));
        return .{};
    }

    if vm.program.globals.count > old_globals_count {
        for r: vm.realms {
            if r.globals.count < vm.program.globals.count {
                old_count := r.globals.count;
                new_count := vm.program.globals.count;
                new_globals: [] Value;
                {
                    push_allocator(context.default_allocator);
                    new_globals = NewArray(new_count, Value);
                }
                memcpy(new_globals.data, r.globals.data, old_count * size_of(Value));
                for global_index: old_count..new_count-1 {
                    is_declared := global_index < vm.program.declared_globals.count && vm.program.declared_globals[global_index];
                    new_globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
                }
                old_data := r.globals.data;
                r.globals = new_globals;
                if old_data free(old_data);
            }
        }
    }

    if vm.program.has_error {
        throw_exception(vm, tprint("SyntaxError: %", vm.program.error_message));
        vm.program.has_error = false;
        vm.program.error_message = "";
        return .{};
    }

    if !eval_func return .{ type = .UNDEFINED };

    if !eval_is_strict {
        instantiate_global_eval_bindings(vm, function_names, var_names);
    }

    result := execute_function(vm, eval_func, .[], .{});
    return result;
}

realm_constructor :: (vm: *Vm, this: Value, final_arguments: [] Value, is_new: bool) -> Value {
    realm_object           := allocate_object(vm);
    realm_object.prototype  = null;

    realm         := New(Realm);
    realm.globals  = NewArray(vm.program.globals.count, Value);
    for global_index: 0..realm.globals.count-1 {
        is_declared := global_index < vm.program.declared_globals.count && vm.program.declared_globals[global_index];
        realm.globals[global_index] = ifx is_declared then Value.{ type = .UNDEFINED } else Value.{ type = .EMPTY };
    }

    array_add(*vm.realms, realm);

    old_realm := vm.current_realm;

    vm.current_realm = realm;

    init_common_vm_globals(vm);

    realm.async_function_prototype = vm.async_function_prototype;
    realm.generator_function_prototype = vm.generator_function_prototype;
    realm.async_generator_function_prototype = vm.async_generator_function_prototype;

    vm.current_realm = old_realm;

    realm_object.realm = realm;

    import_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = realm_import,
    };

    set_object_property(vm, realm_object, "import", import_value);

    run_value := Value.{
        type            = .NATIVE_FUNCTION,
        native_function = realm_run,
    };

    set_object_property(vm, realm_object, "run", run_value);

    return .{ type = .OBJECT, object = realm_object };
}

realm_run :: (vm: *Vm, this: Value, final_arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.realm && final_arguments.count > 0 {
        callee := final_arguments[0];

        if callee.type == .FUNCTION {
            old_realm        := vm.current_realm;
            vm.current_realm  = this.object.realm;

            function_arguments: [] Value;
            if final_arguments.count > 1 {
                view       := final_arguments;
                view.data  += 1;
                view.count -= 1;

                function_arguments = view;
            }

            result := call_value(vm, .{}, callee, function_arguments);

            vm.current_realm = old_realm;

            return result;
        }
    }

    return .{ type = .UNDEFINED };
}

realm_import :: (vm: *Vm, this: Value, final_arguments: [] Value, is_new: bool) -> Value {
    if this.type == .OBJECT && this.object.realm && final_arguments.count > 0 {
        name_value := final_arguments[0];

        if name_value.type == .STRING {
            name := name_value.s;

            found, index := get_global_index(vm, name);;
            if found return this.object.realm.globals[index];
        }
    }

    return .{ type = .UNDEFINED };
}

generator_next :: (vm: *Vm, this: Value, final_arguments: [] Value, is_new: bool) -> Value {
    generator_object: *Gc_Object;

    if      this.type == .GENERATOR                                generator_object = this.generator_object;
    else if this.type == .OBJECT && this.object.kind == .GENERATOR generator_object = this.object;

    is_async := generator_object && generator_object.generator_function && ((generator_object.generator_function.flags & .ASYNC) != 0);

    if !generator_object || generator_object.generator_closed {
        result := allocate_object(vm);

        set_object_property(vm, result, "value", .{ type = .UNDEFINED });
        set_object_property(vm, result, "done", .{ type = .BOOLEAN, boolean = true });

        if is_async {
            promise_value := allocate_promise(vm);
            promise_resolve_inner(vm, promise_value, .{ type = .OBJECT, object = result });
            return promise_value;
        }

        return .{ type = .OBJECT, object = result };
    }

    if generator_object.generator_executing {
        throw_exception(vm, "TypeError: Generator is already executing");
        return .{ type = .UNDEFINED };
    }

    generator_object.generator_executing = true;
    function_result := execute_function(vm, generator_object.generator_function, .[], .{}, generator_object);
    generator_object.generator_executing = false;

    if vm.has_exception {
        generator_object.generator_closed = true;
        exc := vm.exception;
        vm.has_exception = false;
        if is_async {
            promise_value := allocate_promise(vm);
            promise_reject_inner(vm, promise_value, exc);
            return promise_value;
        }
        throw_exception(vm, exc);
        return .{};
    }

    is_done         := generator_object.generator_closed;
    result          := allocate_object(vm);

    set_object_property(vm, result, "value", function_result);
    set_object_property(vm, result, "done", .{ type = .BOOLEAN, boolean = is_done });

    if is_async {
        promise_value := allocate_promise(vm);
        promise_resolve_inner(vm, promise_value, .{ type = .OBJECT, object = result });
        return promise_value;
    }

    return .{ type = .OBJECT, object = result };
}

async_resumer :: (vm: *Vm, this: Value, final_arguments: [] Value, is_new: bool) -> Value {
    function_object := ifx vm.current_native_callee.type == .NATIVE_FUNCTION vm.current_native_callee.object else this.object;
    if function_object && function_object.fields.count >= 2 {
        async_object         := function_object.fields[0].object;
        destination_register := cast(int) function_object.fields[1].number;
        is_rejected          := (function_object.fields.count > 2 && function_object.fields[2].type == .BOOLEAN && function_object.fields[2].boolean);
        resolved_value       := ifx final_arguments.count > 0 final_arguments[0] else Value.{};

        if is_rejected {
            vm.has_exception = true;
            vm.exception     = resolved_value;
        } else {
            async_object.generator_registers[destination_register] = resolved_value;
        }

        execute_function(vm, async_object.generator_function, .[], .{}, async_object);
        if vm.has_exception {
            exception := vm.exception;
            vm.has_exception = false;
            if async_object.async_promise.type == .OBJECT {
                promise_reject_inner(vm, async_object.async_promise, exception);
            }
        }
    }

    return .{};
}

generate_stack_trace :: (vm: *Vm, current_function: *Bytecode_Function, current_pc: *Instruction) {
    builder: String_Builder;
    init_string_builder(*builder);
    defer free_buffers(*builder);

    append_stack_frame(vm, *builder, current_function, current_pc);

    for index: 0 .. vm.call_frames.count - 1 {
        frame_index := vm.call_frames.count - 1 - index;
        frame := vm.call_frames[index];
        append_stack_frame(vm, *builder, frame.function, frame.pc_pointer);
    }

    vm.stack_trace = allocate_string_from_builder(vm, *builder);
}

append_stack_frame :: (vm: *Vm, builder: *String_Builder, function: *Bytecode_Function, instruction_pointer: *Instruction) {
    name := function.name;
    if !name name = "<anonymous>";

    line: u32 = 0;
    if instruction_pointer {
        instruction := instruction_pointer - 1;
        line = instruction.line;
    }

    print_to_builder(builder, "    at % (line %)\n", name, line);
}

append_iterable_to_array :: (vm: *Vm, target_array: *Gc_Object, iterable: Value) {
    if iterable.type == .UNDEFINED || iterable.type == .NULL {
        throw_exception(vm, "TypeError: Spread syntax requires iterable to be not null or undefined");
        return;
    }

    lookup_object: *Gc_Object;
    if iterable.type == {
        case .OBJECT; #through;
        case .ARRAY; #through;
        case .FUNCTION; #through;
        case .NATIVE_FUNCTION; #through;
        case .SYMBOL;
            lookup_object = iterable.object;
        case .GENERATOR;
            lookup_object = iterable.generator_object;
        case .STRING;
            lookup_object = vm.string_prototype;
        case .NUMBER;
            lookup_object = vm.number_prototype;
        case .BOOLEAN;
            lookup_object = vm.boolean_prototype;
        case .BIGINT;
            lookup_object = vm.bigint_prototype;
        case;
            throw_exception(vm, "TypeError: object is not iterable");
            return;
    }

    found_method, iterator_method := lookup_property(vm, lookup_object, "@@Symbol.iterator", has_receiver = true, receiver = iterable);
    if vm.has_exception return;

    if !found_method || iterator_method.type == .UNDEFINED {
        if iterable.type == .STRING {
            byte_index := 0;
            while byte_index < iterable.s.count {
                lead_byte := iterable.s[byte_index];
                character_length := 1;
                if lead_byte < 0x80 {
                    character_length = 1;
                } else if (lead_byte & 0xE0) == 0xC0 {
                    character_length = 2;
                } else if (lead_byte & 0xF0) == 0xE0 {
                    character_length = 3;
                } else if (lead_byte & 0xF8) == 0xF0 {
                    character_length = 4;
                }
                if byte_index + character_length > iterable.s.count {
                    character_length = iterable.s.count - byte_index;
                }
                character_value := Value.{
                    type = .STRING,
                    s    = allocate_string(vm, slice(iterable.s, byte_index, character_length)),
                };
                array_add(*target_array.elements, character_value);
                write_barrier(vm, target_array, character_value);
                byte_index += character_length;
            }
            return;
        }

        throw_exception(vm, "TypeError: object is not iterable");
        return;
    }

    if iterator_method.type != .FUNCTION && iterator_method.type != .NATIVE_FUNCTION {
        throw_exception(vm, "TypeError: Symbol.iterator is not a function");
        return;
    }

    iterator := call_value(vm, iterable, iterator_method, .[]);
    if vm.has_exception return;

    iterator_object: *Gc_Object;
    if iterator.type == .OBJECT || iterator.type == .ARRAY || iterator.type == .FUNCTION || iterator.type == .NATIVE_FUNCTION {
        iterator_object = iterator.object;
    } else if iterator.type == .GENERATOR {
        iterator_object = iterator.generator_object;
    }

    if !iterator_object {
        throw_exception(vm, "TypeError: Result of the Symbol.iterator method is not an object");
        return;
    }

    found_next, next_method := lookup_property(vm, iterator_object, "next", has_receiver = true, receiver = iterator);
    if vm.has_exception return;

    if !found_next || (next_method.type != .FUNCTION && next_method.type != .NATIVE_FUNCTION) {
        throw_exception(vm, "TypeError: iterator next is not a function");
        return;
    }

    while true {
        next_result := call_value(vm, iterator, next_method, .[]);
        if vm.has_exception return;

        result_object: *Gc_Object;
        if next_result.type == .OBJECT || next_result.type == .ARRAY || next_result.type == .FUNCTION || next_result.type == .NATIVE_FUNCTION {
            result_object = next_result.object;
        } else if next_result.type == .GENERATOR {
            result_object = next_result.generator_object;
        }

        if !result_object {
            throw_exception(vm, "TypeError: Iterator result is not an object");
            return;
        }

        found_done, done_value := lookup_property(vm, result_object, "done", has_receiver = true, receiver = next_result);
        if vm.has_exception return;
        if found_done && is_truthy(done_value) break;

        found_value, element_value := lookup_property(vm, result_object, "value", has_receiver = true, receiver = next_result);
        if vm.has_exception return;
        if !found_value element_value = .{ type = .UNDEFINED };

        array_add(*target_array.elements, element_value);
        write_barrier(vm, target_array, element_value);
    }
}

parse_array_index_key :: (key: string) -> bool, u32 {
    if key.count == 0 return false, 0;
    if key.count > 1 && key[0] == #char "0" return false, 0;

    parsed_value: u64 = 0;
    for byte_index: 0..key.count - 1 {
        character := key[byte_index];
        if character < #char "0" || character > #char "9" return false, 0;
        parsed_value = parsed_value * 10 + cast(u64) (character - #char "0");
        if parsed_value >= 0xFFFF_FFFF return false, 0;
    }

    return true, cast(u32) parsed_value;
}

has_own_property_for_spread :: (object: *Gc_Object, key: string) -> bool {
    is_array_index, parsed_index := parse_array_index_key(key);
    if is_array_index && cast(int) parsed_index < object.elements.count {
        if object.elements[cast(int) parsed_index].type != .EMPTY return true;
    }

    if object.shape {
        offset_pointer := table_find_pointer(*object.shape.property_offsets, key);
        if offset_pointer && offset_pointer.* < object.fields.count && object.fields[offset_pointer.*].type != .EMPTY {
            return true;
        }
        if object.shape.has_accessors {
            getter_offset := table_find_pointer(*object.shape.property_offsets, tprint("%__getter__", key));
            if getter_offset && getter_offset.* < object.fields.count && object.fields[getter_offset.*].type != .EMPTY {
                return true;
            }
            setter_offset := table_find_pointer(*object.shape.property_offsets, tprint("%__setter__", key));
            if setter_offset && setter_offset.* < object.fields.count && object.fields[setter_offset.*].type != .EMPTY {
                return true;
            }
        }
    }

    return false;
}

copy_single_data_property :: (vm: *Vm, destination_object: *Gc_Object, source_object: *Gc_Object, source_value: Value, key: string) {
    if !has_own_property_for_spread(source_object, key) return;

    is_enumerable := true;
    if source_object.shape && source_object.shape.has_attributes {
        found_enumerable, enumerable_value := lookup_property(vm, source_object, make_attr_name("attr_enumerable_", key));
        if found_enumerable && enumerable_value.type == .BOOLEAN {
            is_enumerable = enumerable_value.boolean;
        }
    }
    if !is_enumerable return;

    found_value, property_value := lookup_property(vm, source_object, key, has_receiver = true, receiver = source_value);
    if vm.has_exception return;
    if !found_value property_value = .{ type = .UNDEFINED };

    if destination_object.shape && destination_object.shape.has_accessors {
        getter_offset := table_find_pointer(*destination_object.shape.property_offsets, tprint("%__getter__", key));
        if getter_offset && getter_offset.* < destination_object.fields.count {
            destination_object.fields[getter_offset.*] = .{ type = .EMPTY };
        }
        setter_offset := table_find_pointer(*destination_object.shape.property_offsets, tprint("%__setter__", key));
        if setter_offset && setter_offset.* < destination_object.fields.count {
            destination_object.fields[setter_offset.*] = .{ type = .EMPTY };
        }
    }

    set_own_property(vm, destination_object, key, property_value);
}

copy_data_properties :: (vm: *Vm, destination_object: *Gc_Object, source_value: Value) {
    if source_value.type == .UNDEFINED || source_value.type == .NULL return;

    if source_value.type == .STRING {
        for character_index: 0..source_value.s.count - 1 {
            key_string := allocate_string(vm, tprint("%", character_index));
            character_value := Value.{
                type = .STRING,
                s    = allocate_string(vm, slice(source_value.s, character_index, 1)),
            };
            set_own_property(vm, destination_object, key_string, character_value);
        }
        return;
    }

    source_object: *Gc_Object;
    if source_value.type == {
        case .OBJECT; #through;
        case .ARRAY; #through;
        case .FUNCTION; #through;
        case .NATIVE_FUNCTION;
            source_object = source_value.object;
        case .GENERATOR;
            source_object = source_value.generator_object;
    }
    if !source_object return;

    seen_keys: Table(string, bool);
    seen_keys.allocator = temp;

    numeric_keys: [..] Indexed_Property_Key;
    numeric_keys.allocator = temp;

    string_keys: [..] string;
    string_keys.allocator = temp;

    symbol_keys: [..] string;
    symbol_keys.allocator = temp;

    for element_value, element_index: source_object.elements {
        if element_value.type == .EMPTY continue;
        key_string := allocate_string(vm, tprint("%", element_index));
        if !table_contains(*seen_keys, key_string) {
            table_add(*seen_keys, key_string, true);
            array_add(*numeric_keys, .{ index = cast(u32) element_index, key = key_string });
        }
    }

    if source_object.shape {
        for raw_key, field_index: source_object.shape.property_names {
            if starts_with(raw_key, "attr_") continue;
            if field_index >= source_object.fields.count || source_object.fields[field_index].type == .EMPTY continue;

            property_key := raw_key;
            if source_object.shape.has_accessors {
                if ends_with(raw_key, "__getter__") || ends_with(raw_key, "__setter__") {
                    property_key = slice(raw_key, 0, raw_key.count - 10);
                }
            }

            if table_contains(*seen_keys, property_key) continue;
            table_add(*seen_keys, property_key, true);

            if starts_with(property_key, "@@") {
                array_add(*symbol_keys, property_key);
            } else {
                is_array_index, parsed_index := parse_array_index_key(property_key);
                if is_array_index {
                    array_add(*numeric_keys, .{ index = parsed_index, key = property_key });
                } else {
                    array_add(*string_keys, property_key);
                }
            }
        }
    }

    for sort_index: 1..numeric_keys.count - 1 {
        current_entry := numeric_keys[sort_index];
        insert_index := sort_index;
        while insert_index > 0 && numeric_keys[insert_index - 1].index > current_entry.index {
            numeric_keys[insert_index] = numeric_keys[insert_index - 1];
            insert_index -= 1;
        }
        numeric_keys[insert_index] = current_entry;
    }

    for entry: numeric_keys {
        copy_single_data_property(vm, destination_object, source_object, source_value, entry.key);
        if vm.has_exception return;
    }
    for property_key: string_keys {
        copy_single_data_property(vm, destination_object, source_object, source_value, property_key);
        if vm.has_exception return;
    }
    for property_key: symbol_keys {
        copy_single_data_property(vm, destination_object, source_object, source_value, property_key);
        if vm.has_exception return;
    }
}

Indexed_Property_Key :: struct {
    index: u32;
    key:   string;
}