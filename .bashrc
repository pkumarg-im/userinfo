# User defined alias and functions
alias ll='ls -lrt'
alias la='ls -A'
alias l='ls -CF'
alias ff='find . -type f -name'
alias gitMod='git status | grep -E "modified|new file|deleted"'
alias gitClean='git clean -fdx'
alias 7zUltra='7z a -t7z -m0=lzma2 -mx=9 -mfb=64 -md=32m -ms=on -mhe=on'
alias checkSpaceUsage='sudo du -sh /home/* | grep "^[0-9]*G" | sort -r'
alias splitFile1GB='split -C 1073741824'
alias countConflictedFiles='git status | grep -E "both modified|both added" | wc -l'
alias makeEnvTar='tar zcvf UserInfo.tgz .bashrc .vim* .tmux*'
alias tarL1Logs="tar zcvf \"L1Logs_\$(date '+%d-%b-%Y_%H-%M-%S')\".tgz *.log *.txt"
alias ownFilesInCurrDir=own_files_in_curr_dir
alias ownFile='sudo chown -R $USER:$USER'
alias tcpDump='sudo tcpdump -Z $USER'
alias rsyncTo='rsync -azhP'
alias dmesg='dmesg --time-format=iso'
alias IP='ip a | grep "inet " | grep -E -o "[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}"'
alias sshKeyGen_ed25519='ssh-keygen -t ed25519'
alias psRT='ps -e ww -o pid,ppid,class,policy,pri,rtprio,psr,exe,args'
alias runWithVG='valgrind --leak-check=full --show-leak-kinds=all --track-origins=yes'
alias hexDumpToBin='xxd -r -p'

# tmux related alias
alias tmx='tmux -2'
alias tmxat='tmx attach-session -t'
function tmx_start_logging() {
    # 1. Quiet Error Checks
    [ -z "$TMUX" ] && echo "Error: Not inside a tmux session." && return 1
    [ -z "$1" ] && echo "Usage: tmx_start_logging <filename>" && return 1

    # 2. Get the session base directory and resolve the log path
    local session_base_dir abs_path
    session_base_dir=$(tmux display-message -p '#{session_path}')
    abs_path=$(readlink -f "${session_base_dir}/$1")

    # 3. Stop existing logging, clear terminal screen, and wipe scrollback
    tmux pipe-pane
    clear && tmux clear-history

    # 4. Start fresh logging with file overwrite (>)
    tmux pipe-pane "cat > '$abs_path'"

    # 5. Output only the target file path
    echo "Logging at path: $abs_path"
}
alias tmx_stop_logging='[ -n "$TMUX" ] && tmux pipe-pane && echo "Stopped logging tmux pane"'

# Get isolated cores from sysfs, expands ranges, removes sibling
# cores (hyperthreads), and returns a compact range format suitable for taskset.
#
# Example: If isolated cores are "1-30,36" and cores 1,17 are siblings, 17,18 are siblings,
# it will keep 1,18,19-30,36 (one from each sibling pair)
#
# Returns: Compact range format like "1-3,5,7-9"
function get_isolated_cores_except_siblings() {
    local isolated_cores
    local expanded_cores
    local part
    local start
    local end
    local i
    local final_cores
    local processed_cores
    local core
    local siblings
    local sib
    local result
    local prev
    local range_start

    isolated_cores=$(cat /sys/devices/system/cpu/isolated 2>/dev/null || echo "")
    # Handle case where no isolated cores exist
    if [[ -z "$isolated_cores" ]]; then
        echo ""
        return
    fi

    # isolated_cores will be like:  1-30,36
    # Convert ranges to individual cores
    expanded_cores=""
    for part in ${isolated_cores//,/ }; do
        if [[ $part == *-* ]]; then
            IFS='-' read -r start end <<< "$part"
            for ((i=start; i<=end; i++)); do
                expanded_cores+="$i "
            done
        else
            expanded_cores+="$part "
        fi
    done

    # Remove siblings from expanded_cores to avoid using hyperthreads
    # This keeps one core from each sibling pair for better performance
    final_cores=""
    processed_cores=""
    for core in $expanded_cores; do
        # Skip if this core was already processed as a sibling
        if [[ " $processed_cores " == *" $core "* ]]; then
            continue
        fi

        # Add this core to final list
        final_cores+="$core "
        processed_cores+="$core "

        # Mark all siblings as processed so they won't be added
        siblings=$(cat /sys/devices/system/cpu/cpu$core/topology/thread_siblings_list 2>/dev/null || echo "$core")
        for sib in ${siblings//,/ }; do
            if [[ "$sib" != "$core" ]] && [[ " $expanded_cores " == *" $sib "* ]]; then
                processed_cores+="$sib "
            fi
        done
    done

    # Compress ranges into the format 1-3,5,7-9
    result=""
    prev=""
    range_start=""
    for core in $(echo "$final_cores" | tr ' ' '\n' | sort -n); do
        if [[ -z "$prev" ]]; then
            range_start=$core
        elif [[ $((core - prev)) -ne 1 ]]; then
            if [[ "$range_start" == "$prev" ]]; then
                result+="$range_start,"
            else
                result+="$range_start-$prev,"
            fi
            range_start=$core
        fi
        prev=$core
    done
    # Add the last range
    if [[ -n "$prev" ]]; then
        if [[ "$range_start" == "$prev" ]]; then
            result+="$range_start"
        else
            result+="$range_start-$prev"
        fi
    fi

    # Return the final result
    echo "${result%,}"
}

function launchOnIsoaltedRTCores() {
    chrt -r 1 taskset -c "$(get_isolated_cores_except_siblings)" "$@"
}

function splitPCAP() {
    if [ $# -ne 3 ]; then
        echo "Usage: splitPCAP <old file name> <new file name> <Size in Mb>"
        return
    fi

    local input_file=$1
    local output_prefix=$2
    local split_size_mb=$3
    local fileName

    # Split file
    tcpdump -r "$input_file" -w "$output_prefix" -C "$split_size_mb" 2>/dev/null

    # Rename splited files with *.pcapng
    while IFS= read -r -d '' fileName; do
        mv -- "$fileName" "${fileName}.pcapng"
    done < <(find . -type f -name "${output_prefix}*" -print0)
}

function try_ping() {
    if [ $# -eq 0 ]; then
        echo "Usage: try_ping <host/ip>"
        return 1
    fi

    local host=$1
    local ping_cmd

    # Detect OS and use appropriate ping syntax
    if [[ "$(uname -o)" == CYGWIN* ]] || [[ "$(uname -o)" == MSYS* ]]; then

        # Windows ping syntax (via MobaXterm/Git Bash/Cygwin)
        ping_cmd="ping -n 1 -w 1000"
    else
        # Linux/Unix ping syntax
        ping_cmd="ping -c 1 -W 1"
    fi

    echo "Trying to ping $host..."

    while ! $ping_cmd "$host" &> /dev/null; do
        sleep 1
    done

    echo "$host is reachable!"
}

function own_files_in_curr_dir() {
    shopt -s nullglob
    local files=(* .[^.]*)
    shopt -u nullglob
    if [ ${#files[@]} -gt 0 ]; then
        sudo chown -R "$USER:$USER" "${files[@]}"
    fi
}

# Color mapping
grey='\[\033[1;30m\]'
red='\[\033[0;31m\]'
RED='\[\033[1;31m\]'
green='\[\033[0;32m\]'
GREEN='\[\033[1;32m\]'
yellow='\[\033[0;33m\]'
YELLOW='\[\033[1;33m\]'
purple='\[\033[0;35m\]'
PURPLE='\[\033[1;35m\]'
white='\[\033[0;37m\]'
WHITE='\[\033[1;37m\]'
blue='\[\033[0;34m\]'
BLUE='\[\033[1;34m\]'
cyan='\[\033[0;36m\]'
CYAN='\[\033[1;36m\]'
NC='\[\033[0m\]'

if [[ $EUID -eq 0 ]]; then
    export PS1="$RED[\u@\h \W]$NC"
else
    export PS1="$GREEN[\u@\h \W]$NC"
fi
export EDITOR=vim
export GIT_EDITOR=vim
