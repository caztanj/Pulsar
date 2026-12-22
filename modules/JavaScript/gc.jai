allocate_object :: (vm: *Vm) -> *Gc_Object {
    if vm.gc.young_object_count >= vm.gc.young_threshold {
        if vm.gc.old_object_count >= vm.gc.old_threshold collect_garbage_major(vm);
        else                                             collect_garbage_minor(vm);
    }

    object: *Gc_Object;
    #if TRACE_ALLOCATIONS {
        is_from_pool := false;
    }

    if vm.gc.object_pool {
        object            = vm.gc.object_pool;
        vm.gc.object_pool = object.next;
        #if TRACE_ALLOCATIONS {
            is_from_pool = true;
        }

        array_reset(*object.fields);
        array_reset(*object.elements);

        object.primitive_value = .{};
        object.map_entries.count = 0;
        object.map_entries.allocated = 0;
        object.map_entries.data = null;
        object.promise_then_callbacks.count = 0;
        object.promise_then_callbacks.allocated = 0;
        object.promise_then_callbacks.data = null;
        object.generator_registers.count = 0;
        object.generator_registers.allocated = 0;
        object.generator_registers.data = null;
        object.generator_arguments.count = 0;
        object.generator_arguments.allocated = 0;
        object.generator_arguments.data = null;
        object.generator_this = .{};

        object.marked                       = false;
        object.prototype                    = vm.object_prototype;
        object.home_object                  = null;
        object.fields.count                 = 0;
        object.elements.count               = 0;
        object.kind                         = .PLAIN;
        object.realm                        = vm.current_realm;
        object.shape                        = vm.root_shape;
        object.primitive_value              = .{};
        object.viewed_array_buffer          = null;
        object.viewed_byte_offset           = 0;
        object.viewed_fixed_length          = -1;
        object.array_length                 = 0;
        object.mapped_registers_data        = null;
        object.mapped_parameter_count       = 0;
        object.is_non_extensible            = false;
    } else {
        push_allocator(context.default_allocator);
        object       = New(Gc_Object);
        object.viewed_fixed_length = -1;
        object.realm = vm.current_realm;
        object.shape = vm.root_shape;
    }

    object.marked            = false;
    object.is_old            = false;
    object.in_remembered_set = false;

    object.next = vm.gc.young_objects;

    vm.gc.young_objects       = object;
    vm.gc.young_object_count += 1;

    if !object.prototype object.prototype = vm.object_prototype;

    #if TRACE_ALLOCATIONS {
        print("[Alloc] Gc_Object % (from_pool: %, young_count: %)\n", object, is_from_pool, vm.gc.young_object_count);
    }

    return object;
}

collect_garbage_major :: (vm: *Vm) {
    push_allocator(context.default_allocator);
    #if TRACE_GARBAGE_COLLECTION {
        young_before   := vm.gc.young_object_count;
        old_before     := vm.gc.old_object_count;
        strings_before := vm.gc.allocated_string_count;
        print("[GC Major] Starting full collection (young: %, old: %, strings: %)\n", young_before, old_before, strings_before);
    }

    mark_roots(vm, false);

    sweep_list :: (vm: *Vm, list_head: **Gc_Object, list_count: *int) {
        previous: *Gc_Object;
        current := list_head.*;

        while current {
            if !current.marked {
                unreachable := current;
                current      = current.next;

                if previous previous.next = current;
                else        list_head.*   = current;

                gc_array_reset(*unreachable.fields);
                gc_array_reset(*unreachable.elements);

                if unreachable.kind == {
                    case .MAP; #through;
                    case .SET; #through;
                    case .WEAK_MAP;
                        array_free(unreachable.map_entries);
                        unreachable.map_entries.count = 0;
                        unreachable.map_entries.allocated = 0;
                        unreachable.map_entries.data = null;
                    case .PROMISE;
                        array_free(unreachable.promise_then_callbacks);
                        unreachable.promise_then_callbacks.count = 0;
                        unreachable.promise_then_callbacks.allocated = 0;
                        unreachable.promise_then_callbacks.data = null;
                    case .GENERATOR; #through;
                    case .ASYNC_EXECUTION;
                        array_free(unreachable.generator_registers);
                        unreachable.generator_registers.count = 0;
                        unreachable.generator_registers.allocated = 0;
                        unreachable.generator_registers.data = null;
                        array_free(unreachable.generator_arguments);
                        unreachable.generator_arguments.count = 0;
                        unreachable.generator_arguments.allocated = 0;
                        unreachable.generator_arguments.data = null;
                    case .REGEXP;
                        #if EXTENSIONS & .REGEXP {
                            RegExp.deinit(*unreachable.regexp);
                        }
                    case .ARRAY_BUFFER; #through;
                    case .SHARED_ARRAY_BUFFER;
                        if unreachable.primitive_value.s.data free(unreachable.primitive_value.s.data);
                    case;
                        if is_typed_array(unreachable.kind) {
                            if unreachable.primitive_value.s.data && !unreachable.viewed_array_buffer free(unreachable.primitive_value.s.data);
                        }
                }

                unreachable.next   = vm.gc.object_pool;
                vm.gc.object_pool  = unreachable;
                list_count.*      -= 1;
            } else {
                current.marked = false;
                previous       = current;
                current        = current.next;
            }
        }
    }

    sweep_list(vm, *vm.gc.young_objects, *vm.gc.young_object_count);
    sweep_list(vm, *vm.gc.old_objects, *vm.gc.old_object_count);

    sweep_environments(vm, true);
    sweep_strings(vm);
    sweep_big_integers(vm);

    if vm.gc.allocated_string_count >= vm.gc.string_threshold / 2 {
        vm.gc.string_threshold = max(10000, vm.gc.allocated_string_count * 2);
    }
    if vm.gc.allocated_big_integer_count >= vm.gc.big_integer_threshold / 2 {
        vm.gc.big_integer_threshold = max(10000, vm.gc.allocated_big_integer_count * 2);
    }

    #if TRACE_GARBAGE_COLLECTION {
        print("[GC Major] Finished full collection | young: % (freed %), old: % (freed %), strings: % (freed %)\n",
            vm.gc.young_object_count, young_before - vm.gc.young_object_count,
            vm.gc.old_object_count, old_before - vm.gc.old_object_count,
            vm.gc.allocated_string_count, strings_before - vm.gc.allocated_string_count);
    }
}

Gc_Object_Kind :: enum u8 {
    PLAIN;
    ARRAY;
    PROMISE;
    BOOLEAN_WRAPPER;
    GENERATOR;
    ASYNC_EXECUTION;
    GLOBAL_PROXY;
    PROXY;
    MAP;
    SET;
    DATE;
    NUMBER_WRAPPER;
    STRING_WRAPPER;
    UINT8_ARRAY;
    INT8_ARRAY;
    UINT16_ARRAY;
    INT16_ARRAY;
    UINT32_ARRAY;
    INT32_ARRAY;
    FLOAT32_ARRAY;
    FLOAT64_ARRAY;
    UINT8_CLAMPED_ARRAY;
    BIGINT64_ARRAY;
    BIGUINT64_ARRAY;
    ARRAY_BUFFER;
    SHARED_ARRAY_BUFFER;
    REGEXP;
    SYMBOL;
    DATA_VIEW;
    BIGINT_WRAPPER;
    ERROR;
    FINALIZATION_REGISTRY;
    WEAK_REF;
    WEAK_MAP;
    WEAK_SET;
    MAP_ITERATOR;
    SET_ITERATOR;
    ARRAY_ITERATOR;
}

Gc_Object :: struct {
    marked:            bool;
    is_old:            bool;
    in_remembered_set: bool;
    is_detached:       bool;
    is_not_constructor: bool;
    is_callable:        bool;

    kind:   Gc_Object_Kind;

    bytecode_function: *Bytecode_Function;

    next: *Gc_Object;

    prototype: *Gc_Object;
    home_object: *Gc_Object;

    fields:   [..] Value;
    elements: [..] Value;

    shape: *Shape;

    realm: *Realm;

    mapped_registers_data: *Value;
    mapped_parameter_count:    int;

    union {
        primitive_value: Value;

        map_entries: [..] Value;

        struct {
            iterated_object: *Gc_Object;
            iterator_index:  int;
            iterator_kind:   int;
        };

        struct {
            promise_status:         Promise_Status;
            promise_result:         Value;
            promise_then_callbacks: [..] Value;
        };

        struct {
            async_promise:       Value;
            generator_pc:        int;
            generator_registers: [..] Value;
            generator_arguments: [..] Value;
            generator_this:      Value;
            generator_function:      *Bytecode_Function;
            generator_closed:    bool;
            generator_executing: bool;
        };

        #if EXTENSIONS & .REGEXP regexp: RegExp.RegExp;
    };

    viewed_array_buffer: *Gc_Object;
    viewed_byte_offset:  int;
    viewed_fixed_length: int = -1;
    array_length:        u32;
    is_non_extensible:   bool;
}

Gc :: struct {
    young_objects:      *Gc_Object;
    young_object_count: int;
    young_threshold:    int;

    old_objects:      *Gc_Object;
    old_object_count: int;
    old_threshold:    int;

    remembered_set:          [..] *Gc_Object;

    object_pool:             *Gc_Object;

    environments:      *Environment;
    environment_count: int;

    environment_pool:  *Environment;
    allocated_strings: *String_Header;
    allocated_string_count: int;
    string_threshold:       int;

    allocated_big_integers:      *Gc_Big_Int;
    allocated_big_integer_count: int;
    big_integer_threshold:       int;
}

#scope_module

init_gc :: (gc: *Gc) {
    gc.young_objects      = null;
    gc.young_object_count = 0;
    gc.old_objects        = null;
    gc.old_object_count   = 0;
    gc.young_threshold    = 4096;
    gc.old_threshold      = 32768;
    gc.environments       = null;
    gc.environment_count  = 0;
    gc.allocated_strings      = null;
    gc.allocated_string_count = 0;
    gc.string_threshold       = 10000;
    gc.allocated_big_integers      = null;
    gc.allocated_big_integer_count = 0;
    gc.big_integer_threshold       = 10000;
}

allocate_environment :: inline (vm: *Vm) -> *Environment {
    environment: *Environment;
    #if TRACE_ALLOCATIONS {
        is_from_pool := false;
    }

    if vm.gc.environment_pool {
        environment            = vm.gc.environment_pool;
        vm.gc.environment_pool = environment.next;
        environment.values.count = 0;
        #if TRACE_ALLOCATIONS {
            is_from_pool = true;
        }
    } else {
        environment = New(Environment);
    }

    environment.marked      = false;
    environment.is_captured = false;
    environment.parent      = null;
    environment.next        = null;
    environment.previous    = null;
    environment.eval_scope  = null;
    environment.new_target  = .{ type = .UNDEFINED };

    #if TRACE_ALLOCATIONS {
        print("[Alloc] Environment % (from_pool: %)\n", environment, is_from_pool);
    }

    return environment;
}

write_barrier :: inline (vm: *Vm, object: *Gc_Object, value: Value) {
    if !object || !object.is_old return;

    target := extract_gc_object(value);

    if !target || target.is_old return;

    if !object.in_remembered_set {
        object.in_remembered_set = true;

        array_add(*vm.gc.remembered_set, object);
    }
}

write_barrier_object :: inline (vm: *Vm, object: *Gc_Object, target: *Gc_Object) {
    if !object || !object.is_old return;
    if !target || target.is_old  return;

    if !object.in_remembered_set {
        object.in_remembered_set = true;

        array_add(*vm.gc.remembered_set, object);
    }
}

collect_garbage_minor :: (vm: *Vm) {
    push_allocator(context.default_allocator);
    #if TRACE_GARBAGE_COLLECTION {
        young_before := vm.gc.young_object_count;
        old_before   := vm.gc.old_object_count;
        print("[GC Minor] Starting collection (young: %, old: %)\n", young_before, old_before);
    }

    mark_roots(vm, true);

    for vm.gc.remembered_set {
        if it.prototype mark_object(vm, it.prototype, true);

        for it.fields      mark_value(vm, it, true);
        for it.elements    mark_value(vm, it, true);

        if it.kind == .MAP || it.kind == .SET || it.kind == .WEAK_MAP {
            for it.map_entries mark_value(vm, it, true);
        } else if it.kind == .PROMISE {
            mark_value(vm, it.promise_result, true);
            for it.promise_then_callbacks mark_value(vm, it, true);
        } else if it.kind == .GENERATOR || it.kind == .ASYNC_EXECUTION {
            for it.generator_registers mark_value(vm, it, true);
            for it.generator_arguments mark_value(vm, it, true);
            mark_value(vm, it.generator_this, true);
            mark_value(vm, it.async_promise, true);
        } else {
            mark_value(vm, it.primitive_value, true);
        }

        it.in_remembered_set = false;
    }

    vm.gc.remembered_set.count = 0;

    previous: *Gc_Object;

    current := vm.gc.young_objects;
    while current {
        if !current.marked {
            unreachable := current;
            current      = current.next;

            if previous previous.next       = current;
            else        vm.gc.young_objects = current;

            gc_array_reset(*unreachable.fields);
            gc_array_reset(*unreachable.elements);

            if unreachable.kind == {
                case .MAP; #through;
                case .SET; #through;
                case .WEAK_MAP;
                    array_free(unreachable.map_entries);
                    unreachable.map_entries.count = 0;
                    unreachable.map_entries.allocated = 0;
                    unreachable.map_entries.data = null;
                case .PROMISE;
                    array_free(unreachable.promise_then_callbacks);
                    unreachable.promise_then_callbacks.count = 0;
                    unreachable.promise_then_callbacks.allocated = 0;
                    unreachable.promise_then_callbacks.data = null;
                case .GENERATOR; #through;
                case .ASYNC_EXECUTION;
                    array_free(unreachable.generator_registers);
                    unreachable.generator_registers.count = 0;
                    unreachable.generator_registers.allocated = 0;
                    unreachable.generator_registers.data = null;
                    array_free(unreachable.generator_arguments);
                    unreachable.generator_arguments.count = 0;
                    unreachable.generator_arguments.allocated = 0;
                    unreachable.generator_arguments.data = null;
                case .REGEXP;
                    #if EXTENSIONS & .REGEXP {
                        RegExp.deinit(*unreachable.regexp);
                    }
                case .ARRAY_BUFFER; #through;
                case .SHARED_ARRAY_BUFFER;
                    if unreachable.primitive_value.s.data free(unreachable.primitive_value.s.data);
                case;
                    if is_typed_array(unreachable.kind) {
                        if unreachable.primitive_value.s.data && !unreachable.viewed_array_buffer free(unreachable.primitive_value.s.data);
                    }
            }

            unreachable.next = vm.gc.object_pool;

            vm.gc.object_pool         = unreachable;
            vm.gc.young_object_count -= 1;
        } else {
            survivor := current;
            current   = current.next;

            if previous previous.next       = current;
            else        vm.gc.young_objects = current;

            survivor.is_old = true;
            survivor.marked = false;
            survivor.next   = vm.gc.old_objects;

            vm.gc.old_objects         = survivor;
            vm.gc.young_object_count -= 1;
            vm.gc.old_object_count   += 1;
        }
    }

    sweep_environments(vm);

    #if TRACE_GARBAGE_COLLECTION {
        print("[GC Minor] Finished collection | young: % (freed %), old: % (promoted: %)\n",
            vm.gc.young_object_count, young_before - (vm.gc.young_object_count + (vm.gc.old_object_count - old_before)),
            vm.gc.old_object_count, vm.gc.old_object_count - old_before);
    }
}

#scope_file

mark_roots :: (vm: *Vm, $is_minor: bool) {
    for realm: vm.realms {
        for realm.globals mark_value(vm, it, is_minor);
    }

    for vm.call_stack     mark_environment(vm, it);
    for vm.with_objects   mark_object(vm, it, is_minor);
    for vm.loaded_modules mark_value(vm, it.exports, is_minor);

    if vm.current_exports mark_object(vm, vm.current_exports, is_minor);
    if vm.has_exception   mark_value(vm, vm.exception, is_minor);

    for vm.microtask_queue {
        mark_value(vm, it.callback, is_minor);
        mark_value(vm, it.argument, is_minor);
    }

    for vm.timer_queue {
        mark_value(vm, it.callback, is_minor);
        for argument: it.arguments mark_value(vm, argument, is_minor);
    }

    for vm.global_symbol_registry {
        mark_value(vm, it.symbol, is_minor);
    }

    for vm.builtin_prototypes mark_object(vm, it, is_minor);

    if !is_minor {
        vm.root_shape.marked = true;

        if vm.program {
            for function: vm.program.functions {
                for *instruction: function.instructions {
                    for cache_index: 0..instruction.inline_cache.count - 1 {
                        if instruction.inline_cache.shapes[cache_index] {
                            instruction.inline_cache.shapes[cache_index].marked = true;
                        }
                        if instruction.inline_cache.target_shapes[cache_index] {
                            instruction.inline_cache.target_shapes[cache_index].marked = true;
                        }
                    }
                }
            }
        }
    }
}

mark_object :: (vm: *Vm, object: *Gc_Object, $is_minor: bool = false) {
    if !object || object.marked return;
    #if is_minor if object.is_old return;

    object.marked = true;

    if object.prototype mark_object(vm, object.prototype, is_minor);
    if object.home_object mark_object(vm, object.home_object, is_minor);
    if object.shape object.shape.marked = true;
    if object.viewed_array_buffer mark_object(vm, object.viewed_array_buffer, is_minor);

    for object.fields      mark_value(vm, it, is_minor);
    for object.elements    mark_value(vm, it, is_minor);

    if object.kind == .MAP || object.kind == .SET || object.kind == .WEAK_MAP || object.kind == .WEAK_SET {
        for object.map_entries mark_value(vm, it, is_minor);
    } else if object.kind == .MAP_ITERATOR || object.kind == .SET_ITERATOR || object.kind == .ARRAY_ITERATOR {
        if object.iterated_object mark_object(vm, object.iterated_object, is_minor);
    } else if object.kind == .PROMISE {
        mark_value(vm, object.promise_result, is_minor);
        for object.promise_then_callbacks mark_value(vm, it, is_minor);
    } else if object.kind == .GENERATOR || object.kind == .ASYNC_EXECUTION {
        for object.generator_registers mark_value(vm, it, is_minor);
        for object.generator_arguments mark_value(vm, it, is_minor);
        mark_value(vm, object.generator_this, is_minor);
        mark_value(vm, object.async_promise, is_minor);
    } else {
        mark_value(vm, object.primitive_value, is_minor);
    }
}

mark_environment :: (vm: *Vm, environment: *Environment) {
    if !environment       return;
    if environment.marked return;

    environment.marked = true;

    for environment.values mark_value(vm, it);
    if environment.home_object mark_object(vm, environment.home_object);
    if environment.eval_scope mark_object(vm, environment.eval_scope);
    mark_value(vm, environment.new_target);

    mark_environment(vm, environment.parent);
}

mark_value :: (vm: *Vm, value: Value, $is_minor: bool = false) {
    if value.type == {
        case .OBJECT; #through;
        case .ARRAY; #through;
        case .NATIVE_FUNCTION;
            mark_object(vm, value.object, is_minor);
        case .FUNCTION;
            mark_object(vm, value.object, is_minor);
            mark_environment(vm, value.function.environment);
        case .GENERATOR;
            mark_object(vm, value.generator_object, is_minor);
        case .STRING;
            if value.s.data && value.s.count > 0 {
                header := (cast(*String_Header) value.s.data) - 1;
                if header.magic == 0x53545247 && header.count == value.s.count {
                    header.marked = true;
                }
            }
        case .BIGINT;
            if value.big_integer && value.big_integer.magic == BIG_INT_GC_MAGIC {
                value.big_integer.marked = true;
            }
    }
}

extract_gc_object :: inline (value: Value) -> *Gc_Object {
    if value.type == .GENERATOR                                                                                   return value.generator_object;
    if value.type == .OBJECT || value.type == .ARRAY || value.type == .FUNCTION || value.type == .NATIVE_FUNCTION return value.object;

    return null;
}

sweep_strings :: (vm: *Vm) {
    push_allocator(context.default_allocator);
    current_string := vm.gc.allocated_strings;
    while current_string {
        next := current_string.next;
        if !current_string.marked {
            if current_string.previous current_string.previous.next = current_string.next;
            else vm.gc.allocated_strings = current_string.next;

            if current_string.next current_string.next.previous = current_string.previous;

            free(current_string);
            vm.gc.allocated_string_count -= 1;
        } else {
            current_string.marked = false;
        }
        current_string = next;
    }
}

sweep_big_integers :: (vm: *Vm) {
    push_allocator(context.default_allocator);
    current_big_integer := vm.gc.allocated_big_integers;
    while current_big_integer {
        next := current_big_integer.next;
        if !current_big_integer.marked {
            if current_big_integer.previous current_big_integer.previous.next = current_big_integer.next;
            else vm.gc.allocated_big_integers = current_big_integer.next;

            if current_big_integer.next current_big_integer.next.previous = current_big_integer.previous;

            free(current_big_integer);
            vm.gc.allocated_big_integer_count -= 1;
        } else {
            current_big_integer.marked = false;
        }
        current_big_integer = next;
    }
}

sweep_environments :: (vm: *Vm, is_major := false) {
    push_allocator(context.default_allocator);
    previous_environment: *Environment;

    current_environment := vm.gc.environments;
    while current_environment {
        if !current_environment.marked {
            unreachable := current_environment;
            current_environment = current_environment.next;

            if previous_environment previous_environment.next = current_environment;
            else                    vm.gc.environments       = current_environment;

            if current_environment current_environment.previous = previous_environment;

            gc_array_reset(*unreachable.values);

            unreachable.next       = vm.gc.environment_pool;
            vm.gc.environment_pool = unreachable;

            vm.gc.environment_count -= 1;
        } else {
            current_environment.marked   = false;
            current_environment.previous = previous_environment;
            if is_major current_environment.is_captured = true;

            previous_environment = current_environment;
            current_environment  = current_environment.next;
        }
    }

    for vm.call_stack it.marked = false;
}

sweep_shapes :: (vm: *Vm) {
    to_remove: [..] string;

    for current_shape: vm.shapes {
        if current_shape.marked {
            for target_shape, name: current_shape.transitions {
                if !target_shape.marked array_add(*to_remove, name);
            }
            for name: to_remove table_remove(*current_shape.transitions, name);
            to_remove.count = 0;
        }
    }

    array_free(to_remove);

    surviving_shapes: [..] *Shape;

    for vm.shapes {
        if !it.marked {
            array_free(it.property_names);
            array_free(it.fast_offsets);
            deinit(*it.property_offsets);
            deinit(*it.transitions);
            free(it);
        } else {
            it.marked = false;
            array_add(*surviving_shapes, it);
        }
    }

    array_free(vm.shapes);

    vm.shapes = surviving_shapes;
}

gc_array_reset :: inline (array: *$Array_Type) {
    if array.allocated > 64 {
        array_free(array.*);
        array.data      = null;
        array.allocated = 0;
        array.count     = 0;
    } else {
        array.count = 0;
    }
}
