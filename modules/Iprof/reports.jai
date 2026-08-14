log_text_report :: (report: *Report, min_self_time := 0., min_hier_time := 0.) {

    ShouldSkipRow :: (row: Report_Row) -> bool #expand {
        // In text report, skip rows with calls==0. (Note that in MANUAL_MODE, this will also be ignoring zones that were never initialised at all...)
        if row.calls == 0  return true;

        if (`min_self_time > 0) && (row.self_time < `min_self_time)  return true;
        if (`min_hier_time > 0) && (row.hier_time < `min_hier_time)  return true;

        return false;
    }

    NAME_FIELD_WIDTH_MIN :: 28;
    NAME_FIELD_WIDTH_MAX :: 50; // Avoid really big names blowing everything out.

    // Pass 1: Generate strings so we know how wide they are.

    self_time_strings: [..] string;
    hier_time_strings: [..] string;

    self_time_strings.allocator = temp;
    hier_time_strings.allocator = temp;

    array_resize(*self_time_strings, report.records.count);
    array_resize(*hier_time_strings, report.records.count);

    name_max_length := NAME_FIELD_WIDTH_MIN;
    self_max_digits := 2;
    hier_max_digits := 2;
    
    PRECISION :: 3;
    
    for row, index: report.records {
        if ShouldSkipRow(row)  continue;

        name_max_length = max(name_max_length, row.name.count);

        s := tprint("%", formatFloat(row.self_time, trailing_width=PRECISION, zero_removal=.NO));
        found, before, after := split_from_left(s, #char ".");
        self_time_strings[index] = s;
        self_max_digits = max(self_max_digits, before.count);

        s = tprint("%", formatFloat(row.hier_time, trailing_width=PRECISION, zero_removal=.NO));
        found, before, after  = split_from_left(s, #char ".");
        hier_time_strings[index] = s;
        hier_max_digits = max(hier_max_digits, before.count);
    }

    // Pass 2: Format the strings.
    
    MARGIN_A :: 6;
    MARGIN_B :: 6;

    SELF_LABEL :: "self (ms)";
    HIER_LABEL :: "hier (ms)";
    CALLS_LABEL :: "calls";

    name_field_width := name_max_length + 1;
    if name_field_width > NAME_FIELD_WIDTH_MAX  name_field_width = NAME_FIELD_WIDTH_MAX;
    
    builder: String_Builder;

    append_spaces(*builder, name_field_width + self_max_digits + 1 + PRECISION - SELF_LABEL.count);
    append(*builder, SELF_LABEL);

    append_spaces(*builder, MARGIN_A + hier_max_digits + 1 + PRECISION - HIER_LABEL.count);
    append(*builder, HIER_LABEL);

    append_spaces(*builder, MARGIN_B + 1 - CALLS_LABEL.count);
    append(*builder, CALLS_LABEL);
    
    append(*builder, "\n");
    
    for row, index: report.records {
        if ShouldSkipRow(row)  continue;
        
        append(*builder, row.name);
        spaces := name_field_width - row.name.count;
        append_spaces(*builder, spaces);
        
        s := self_time_strings[index];
        found, before, after := split_from_left(s, #char ".");  // @Speed: We did this in the first pass, we could just do it again.
        spaces = self_max_digits - before.count;
        append_spaces(*builder, spaces);
        print_to_builder(*builder, "%", s);

        append_spaces(*builder, MARGIN_A);
        
        s  = hier_time_strings[index];
        found, before, after = split_from_left(s, #char ".");  // @Speed: We did this in the first pass, we could just do it again.
        spaces = hier_max_digits - before.count;
        append_spaces(*builder, spaces);
        print_to_builder(*builder, "%", s);

        append_spaces(*builder, MARGIN_B);
        
        print_to_builder(*builder, "%", row.calls);

        append(*builder, "\n");
    }

    s := builder_to_string(*builder);
    defer free(s);

    log("%", s);
}


save_csv_report :: (report: *Report, filename: string) {
    #import "File";
    
    PRECISION :: 5;

    NAME_LABEL  :: "name";
    SELF_LABEL  :: "self (ms)";
    HIER_LABEL  :: "hier (ms)";
    CALLS_LABEL :: "calls";

    builder: String_Builder;

    Compiler :: #import "Compiler";
    print_to_builder(*builder, "! Instrumented by: %\n", #run Compiler.get_toplevel_command_line());
    print_to_builder(*builder, "%,%,%,%\n", NAME_LABEL, SELF_LABEL, HIER_LABEL, CALLS_LABEL);
    
    for row, index: report.records {
        print_to_builder(*builder, "%,%,%,%\n",
                         row.name,
                         formatFloat(row.self_time, trailing_width=PRECISION, zero_removal=.NO),
                         formatFloat(row.hier_time, trailing_width=PRECISION, zero_removal=.NO),
                         row.calls);
    }                         

    success := write_entire_file(filename, *builder);
    if !success {
        log_error("[Iprof] Unable to write a CSV report to file '%'!\n", filename);
    }
}


#scope_file

append_spaces :: (builder: *String_Builder, spaces: int) {
    for 1..spaces append(builder, " ");
}
