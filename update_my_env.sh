#!/bin/bash

merge_shell_config() {
	local source=$1 destination=$2 temp input
	temp=$(mktemp "${destination}.XXXXXX") || return 1
	input=$destination
	if [ -e "$destination" ]; then
		cp -p "$destination" "$temp" || { rm -f "$temp"; return 1; }
	else
		input=/dev/null
	fi

	if ! awk '
		function name_of(line) {
			if (line ~ /^alias[[:space:]]+[[:alnum:]_]+=/) {
				sub(/^alias[[:space:]]+/, "", line)
				sub(/=.*/, "", line)
				return "command:" line
			}
			if (line ~ /^(function[[:space:]]+)?[[:alpha:]_][[:alnum:]_]*[[:space:]]*\(\)[[:space:]]*\{/) {
				sub(/^function[[:space:]]+/, "", line)
				sub(/[[:space:]]*\(.*/, "", line)
				return "command:" line
			}
			if (line ~ /^(export[[:space:]]+)?[[:alpha:]_][[:alnum:]_]*=/) {
				sub(/^export[[:space:]]+/, "", line)
				sub(/=.*/, "", line)
				return "variable:" line
			}
			if (line ~ /^export[[:space:]]+[[:alpha:]_][[:alnum:]_]*[[:space:]]*$/) {
				sub(/^export[[:space:]]+/, "", line)
				sub(/[[:space:]]+$/, "", line)
				return "export:" line
			}
			return ""
		}
		function is_function(line) {
			return line ~ /^(function[[:space:]]+)?[[:alpha:]_][[:alnum:]_]*[[:space:]]*\(\)[[:space:]]*\{/
		}
		function is_prompt(line) {
			return line == "if [[ $EUID -eq 0 ]]; then"
		}
		FILENAME == ARGV[1] {
			source_lines[++source_count] = $0
			if (source_block) {
				if ((source_block == "function" && /^}[[:space:]]*$/) ||
					(source_block == "prompt" && /^fi[[:space:]]*$/))
					source_block = ""
				next
			}
			if (/^[[:space:]]*(#|$)/) next
			if (is_prompt($0)) {
				source_block = "prompt"
				keys["prompt"] = 1
				keys["variable:PS1"] = 1
				next
			}
			key = name_of($0)
			if (key == "") {
				print "Unsupported source configuration at line " FNR > "/dev/stderr"
				failed = 1
				exit 1
			}
			keys[key] = 1
			if (is_function($0)) {
				if ($0 !~ /\{[[:space:]]*$/) {
					print "Unsupported function at line " FNR > "/dev/stderr"
					failed = 1
					exit 1
				}
				source_block = "function"
			}
			next
		}
		{
			if ($0 == "# BEGIN userinfo managed configuration") {
				if (managed || found_managed) {
					print "Invalid managed configuration block" > "/dev/stderr"
					failed = 1
					exit 1
				}
				managed = found_managed = 1
				next
			}
			if ($0 == "# END userinfo managed configuration") {
				if (!managed) {
					print "Invalid managed configuration block" > "/dev/stderr"
					failed = 1
					exit 1
				}
				managed = 0
				next
			}
			if (managed) next
			if (target_block) {
				if (!discard) print
				if ((target_block == "function" && /^}[[:space:]]*$/) ||
					(target_block == "prompt" && /^fi[[:space:]]*$/)) {
					target_block = ""
					discard = 0
				}
				next
			}
			if (is_function($0)) {
				if ($0 !~ /\{[[:space:]]*$/) {
					print "Unsupported destination function at line " FNR > "/dev/stderr"
					failed = 1
					exit 1
				}
				target_block = "function"
				discard = (name_of($0) in keys)
				if (!discard) print
				next
			}
			if (is_prompt($0) && ("prompt" in keys)) {
				target_block = "prompt"
				discard = 1
				next
			}
			key = name_of($0)
			if (key == "" || !(key in keys)) print
		}
		END {
			if (failed) exit 1
			if (source_block || target_block || managed) {
				print "Unterminated configuration block" > "/dev/stderr"
				exit 1
			}
			print ""
			print "# BEGIN userinfo managed configuration"
			for (line_number = 1; line_number <= source_count; line_number++) print source_lines[line_number]
			print "# END userinfo managed configuration"
		}
	' "$source" "$input" > "$temp"; then
		rm -f "$temp"
		return 1
	fi
	mv -f "$temp" "$destination" || { rm -f "$temp"; return 1; }
}

merge_shell_config .bashrc "$HOME/.bashrc" || exit 1
merge_shell_config .bash_profile "$HOME/.bash_profile" || exit 1

# Copying common files
cp -rf .tmux* .vim* "$HOME/"

# Copying tools
cp -f sshLocalLinux.sh /c/Users/pushpe5x/tools/
