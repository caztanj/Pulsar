main :: () {
    #if DEBUG_MEMORY defer report_memory_leaks();

    success, arguments, is_set, free_arguments := parse_arguments(Arguments);
    if !success exit(EXIT_CODE_INVALID_ARGUMENTS);

    permissions: Permission;
    if arguments.network    permissions |= .NETWORK;
    if arguments.filesystem permissions |= .FILESYSTEM;

    if arguments.repl {
        run_repl(permissions);
        exit(EXIT_CODE_SUCCESS);
    }

    if free_arguments.count != 1 {
        log_error("Usage: Pulsar [options] <file.js>");
        exit(EXIT_CODE_INVALID_ARGUMENTS);
    }

    file_path := free_arguments[0];

    code:, success = read_entire_file(file_path);
    if !success {
        log_error("Could not read file: %", file_path);
        exit(EXIT_CODE_FILE_NOT_FOUND);
    }

    error, error_message, tokens := tokenize(code,, temp);
    if error {
        log_error("%", error_message);
        exit(EXIT_CODE_JS_ERROR);
    }

    abstract_syntax_tree := build_ast(code, tokens,, temp);
    if abstract_syntax_tree.has_error {
        log_error("Unknown JavaScript: %", abstract_syntax_tree.error_message);
        exit(EXIT_CODE_JS_ERROR);
    }

    optimize_ast(abstract_syntax_tree);

    if arguments.print_ast {
        print("AST:\n%\n\n", abstract_syntax_tree.*);
    }

    bytecode := generate_bytecode(abstract_syntax_tree);
    optimize_bytecode(bytecode);

    if arguments.print_bytecode {
        print("Bytecode:\n");
        print(bytecode);
        print("\n");
    }

    vm := run_bytecode(bytecode, false, permissions = permissions);

    if vm.has_exception {
        print("Uncaught exception: ");
        print(vm, .{}, .[vm.exception]);

        if vm.has_stack_trace {
            print("%\n", vm.stack_trace);
        }

        exit(EXIT_CODE_JS_ERROR);
    }

    reset_temporary_storage();

    deinit(bytecode);
    deinit(vm);

    exit(EXIT_CODE_SUCCESS);
}

Arguments :: struct {
    network:    bool;
    filesystem: bool;

    print_ast:      bool;
    print_bytecode: bool;

    repl:       bool;
}

EXIT_CODE_SUCCESS           :: 0;
EXIT_CODE_INVALID_ARGUMENTS :: 1;
EXIT_CODE_FILE_NOT_FOUND    :: 2;
EXIT_CODE_JS_ERROR          :: 3;

#if OS == .WINDOWS {
    Windows :: #import "Windows";
} else {
    POSIX :: #import "POSIX";
}

#load "repl.jai";

#import "Basic" () (MEMORY_DEBUGGER = DEBUG_MEMORY, TEMP_ALLOCATOR_OVERWRITE_MEMORY = false);
#import "Command_Line";
#import "File";
#import "JavaScript";
#if OS == .LINUX {
    #import "Curl" () (LINUX_USE_SYSTEM_LIBRARY = true);
}
