test_gc :: () {

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);

        object_1 := allocate_object(context.vm);
        object_2 := allocate_object(context.vm);
        expect_total_objects(baseline + 2);

        add_to_globals(.{type = .OBJECT, object = object_1});

        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
        expect_true(context.vm.gc.old_objects == object_1 || context.vm.gc.young_objects == object_1);

        context.vm.current_realm.globals[context.vm.current_realm.globals.count - 1].object = null;
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);

        parent := allocate_object(context.vm);
        child := allocate_object(context.vm);
        expect_total_objects(baseline + 2);

        array_add(*parent.fields, .{type = .OBJECT, object = child});
        add_to_globals(.{type = .OBJECT, object = parent});

        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);

        context.vm.current_realm.globals[context.vm.current_realm.globals.count - 1].object = null;
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object := allocate_object(context.vm);
        expect_total_objects(baseline + 1);
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object := allocate_object(context.vm);
        throw_exception(context.vm, .{type = .OBJECT, object = object});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object := allocate_object(context.vm);
        add_to_globals(.{type = .OBJECT, object = object});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_2 := allocate_object(context.vm);
        array_add(*object_1.fields, .{type = .OBJECT, object = object_2});

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);

        context.vm.exception = .{type = .UNDEFINED};
        context.vm.has_exception = false;
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_2 := allocate_object(context.vm);
        array_add(*object_1.fields, .{type = .OBJECT, object = object_2});
        array_add(*object_2.fields, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_2 := allocate_object(context.vm);
        object_1.prototype = object_2;

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_1.kind = .ARRAY;

        object_2 := allocate_object(context.vm);
        array_add(*object_1.fields, .{type = .OBJECT, object = object_2});

        throw_exception(context.vm, .{type = .ARRAY, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_1.kind = .PROMISE;
        object_2 := allocate_object(context.vm);
        object_3 := allocate_object(context.vm);
        object_1.promise_result = .{type = .OBJECT, object = object_2};
        array_add(*object_1.promise_then_callbacks, .{type = .OBJECT, object = object_3});

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 3);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_1.kind = .GENERATOR;
        object_2 := allocate_object(context.vm);
        array_add(*object_1.generator_registers, .{type = .OBJECT, object = object_2});

        throw_exception(context.vm, .{type = .GENERATOR, generator_object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_1.kind = .ASYNC_EXECUTION;
        object_2 := allocate_object(context.vm);
        object_1.async_promise = .{type = .OBJECT, object = object_2};

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        task: Microtask;
        task.callback = .{type = .OBJECT, object = object_1};
        array_add(*context.vm.microtask_queue, task);
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        context.vm.builtin_prototypes[0] = object_1;
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 1);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        object_2 := allocate_object(context.vm);
        object_1.primitive_value = .{type = .OBJECT, object = object_2};

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });

    test(() => {
        run_test("");
        collect_garbage_major(context.vm);
        baseline := total_objects(context.vm);
        object_1 := allocate_object(context.vm);
        realm := New(Realm);
        realm.globals = NewArray(1, Value);
        array_add(*context.vm.realms, realm);
        object_1.realm = realm;
        object_2 := allocate_object(context.vm);
        realm.globals[0] = .{type = .OBJECT, object = object_2};

        throw_exception(context.vm, .{type = .OBJECT, object = object_1});
        collect_garbage_major(context.vm);
        expect_total_objects(baseline + 2);
    });
}

#scope_file

add_to_globals :: (value: Value) {
    new_globals := NewArray(context.vm.current_realm.globals.count + 1, Value);
    for context.vm.current_realm.globals new_globals[it_index] = it;
    new_globals[new_globals.count - 1] = value;
    if context.vm.current_realm.globals.data free(context.vm.current_realm.globals.data);
    context.vm.current_realm.globals = new_globals;
}

total_objects :: (vm: *Vm) -> int {
    return vm.gc.young_object_count + vm.gc.old_object_count;
}
