build :: () {
    set_build_options_dc(.{ do_output = false });

    arguments := get_build_options().compile_time_command_line;

    w := compiler_create_workspace("Pulsar");

    options := get_build_options(w);
    copy_commonly_propagated_fields(get_build_options(), *options);

    success:, plugins_to_create:, arguments = parse_plugin_arguments(arguments);
    if !success exit(1);

    test         := array_find(arguments, "test");
    test262      := array_find(arguments, "test262");
    test262_full := array_find(arguments, "test262-full");
    release      := array_find(arguments, "release");
    debug_memory := array_find(arguments, "debug-memory");

    if      test                    options.output_executable_name = "pulsar_tests";
    else if test262 || test262_full options.output_executable_name = "pulsar_test262";
    else                            options.output_executable_name = "pulsar";

    if release {
        options.output_path       = "build_release";
        options.intermediate_path = "build_release";
        set_optimization(*options, .OPTIMIZED);
    } else {
        options.output_path       = "build_debug";
        options.intermediate_path = "build_debug";
        set_optimization(*options, .DEBUG);
    }

    set_build_options(options, w);

    plugins: [..] *Metaprogram_Plugin;
    success = init_plugins(plugins_to_create, *plugins, w);
    if !success exit(1);

    intercept_flags: Intercept_Flags;
    for plugins if it.before_intercept it.before_intercept(it, *intercept_flags);

    compiler_begin_intercept(w, intercept_flags);

    for plugins if it.add_source it.add_source(it);

    if test                         add_build_file("modules/JavaScript/tests/main.jai", w);
    else if test262 || test262_full add_build_file("modules/JavaScript/test262_runner.jai", w);
    else                            add_build_file("main.jai", w);

    if debug_memory add_build_string("DEBUG_MEMORY :: true;", w);
    else            add_build_string("DEBUG_MEMORY :: false;", w);

    while true {
        message := compiler_wait_for_message();
        if !message break;

        for plugins if it.message it.message(it, message);

        if message.kind == {
            case .ERROR;    exit(1);
            case .COMPLETE; break;
        }
    }

    compiler_end_intercept(w);

    for plugins if it.finish   it.finish  (it);
    for plugins if it.shutdown it.shutdown(it);

    if test || test262 || test262_full {
        executable_path := tprint("%/%", options.output_path, options.output_executable_name);

        #if OS == .WINDOWS {
            executable_path = tprint("%.exe", executable_path);
        }

        arguments_to_pass: [..] string;

        array_add(*arguments_to_pass, executable_path);

        if test262_full array_add(*arguments_to_pass, "--full");

        for arguments {
            if it == "test" || it == "test262" || it == "test262-full" || it == "release" continue;
            array_add(*arguments_to_pass, it);
        }

        print("\n=== Running Tests (%) ===\n", executable_path);

        result := run_command(..arguments_to_pass, capture_and_return_output = false);
        if result.exit_code != 0 {
            print("Tests failed with exit code %\n", result.exit_code);
            exit(1);
        }
    }
}

#run,stallable build();

#import "Basic";
#import "Compiler";
#import "File";
#import "Metaprogram_Plugins";
#import "Process";
#import "String";