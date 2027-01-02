include std/filesys.e
include std/cmdline.e
include std/io.e
include std/sequence.e as seq
include std/search.e as srch
include std/regex.e as re
include std/text.e
include std/convert.e

include json.e 

without trace

integer false = 0
integer true = not false
re:regex err_id = re:new("<([0-9]+)>::(.*)")

function is_test_result(sequence line)
    return is_passed_test(line) or is_failed_test(line)
end function

function is_test_summary(sequence line)
    sequence trimmed_line = trim(line)
    if length(trimmed_line) = 0 then
        return false
    end if
    atom first = trimmed_line[1]
    return first >= '0' and first <= '9' and match(" tests run,", trimmed_line)
end function

function is_failed_test(sequence line)
    return starts_with(line, "failed:")
end function

function is_passed_test(sequence line)
    return starts_with(line, "passed:")
end function

function starts_with(sequence line, sequence prefix)
    return match(prefix, trim(line)) = 1
end function

function first_failure(sequence lines, sequence fallback)
    integer capturing = false
    sequence message = ""
    for i = 1 to length(lines) do
        sequence line = lines[i]
        if capturing then
            if is_test_result(line) or is_test_summary(line) then
                return message
            end if
            message &= "\n" & line
        elsif is_failed_test(line) then
            capturing = true
            message = trim(line)
        end if
    end for
    if capturing then
        return message
    end if
    return fallback
end function

function failures(sequence txt)
    sequence parts = seq:split(txt,", ")    
    for i = 1 to length(parts) do
        if match("failed",parts[i]) then
            return parts[i]
        end if
    end for
    return ""
end function

function check_for_error(sequence lines, atom current) 
    sequence message = ""
    object res = re:matches(err_id, lines[current]) 
    if not atom(res) then
        message = res[1]
        atom err_number = to_integer(res[2])
        if err_number = 74 then
            -- need to extract the next line of the data[i]
            message &= (" " & trim(lines[current+1]))
        end if 
        return {true, message}
    else
        return {false, message}
    end if
end function 

function check_for_failure(sequence lines, atom current) 
    sequence message = ""
    integer result = match("100% success", lines[current])
    if result then
        return {false, message}
    end if

    result = match("% success", lines[current])
    if result then
        return {true, first_failure(lines, lines[current])}
    else 
        return {false, message}
    end if
end function 

procedure process(sequence slug, sequence soln_folder, sequence outp_folder)
    sequence solution_dir = canonical_path(soln_folder)
    sequence output_dir = canonical_path(outp_folder)
    sequence results_file = join_path({output_dir, "/results.json"})

    --puts(1, solution_dir & "\n")
    --puts(1, output_dir & "\n")
    --puts(1, results_file & "\n")

    create_directory(output_dir)
    printf(1, "%s: testing...", {slug})
    sequence outfile = join_path({output_dir,"t_" & slug & ".out"})
    sequence cmd = build_commandline({"eui","-batch","-d","UNITTEST",join_path({solution_dir,"t_" & slug & ".e"}),"2>", outfile})
    system(cmd,2)

    atom ifh = open(outfile, "r")
    sequence data = read_lines(ifh)
    close(ifh)

    sequence status = "pass"
    sequence message = ""

    --trace(1)
    
    for i = 1 to length(data) do
        sequence response = check_for_error(data, i)
        if response[1] then
            status = "error"
            message = response[2]
            exit
        end if 

        response = check_for_failure(data, i)
        if response[1] then
            status = "fail"
            message = response[2]
            exit
        end if
    end for
    
    sequence JSON = {JSON_OBJECT, 
        {
            {"features", {JSON_OBJECT, {{"tests", {JSON_ARRAY, {}}}}}},
            {"status", {JSON_STRING, status}}, 
            {"message", {JSON_STRING, message}}
        }
    }

    atom ofh = open(results_file,"w")
    json_print(ofh, JSON, false)
    close(ofh)
end procedure

sequence cmdline = command_line()
if (length(cmdline) < 5) then
    puts(1, "usage: eui ./bin/run.ex exercise-slug path/to/solution/folder/ path/to/output/directory/\n")
else
    process(cmdline[3], cmdline[4], cmdline[5])
end if
