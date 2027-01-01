#!/bin/sh
# rsub
# A helper utility for rset(1)
# Modify file contents using text editing or managed text block

set_defaults() {
	ret=1         # global exit status
	legacy_mode=0 # 1=replace, 2=append
	sel_xn=0      # number of -x filters
	sel_yn=0      # number of -y filters
	sel_x=""
	sel_xx=""
	sel_y=""      # implies -v1
	sel_yy=""     # implies -g1
	cmd_a=""
	cmd_c=""
	cmd_d=""
	cmd_i=""
	: ${RSUB_START:="# start managed block"}
	: ${RSUB_END:="# end managed block"}
	: ${RSUB_DIFF_ARGS:="-U 2"}
}

main() {
	set_defaults
	parse_args "$@"
	init

	if [ $sel_xn -eq 0 ]; then
		replace_block
	else
		apply_edit_rules
	fi

	# Source file exists: check the difference between source and target
	check_diff_source_target

	rm -f $source
	exit $ret
}

usage() {
	>&2 echo "release: ${release}"
	>&2 echo "usage: rsub -x regex [-y regex] [-c text] [-i text] [-a text] [-d] target"
	>&2 echo "usage: rsub target < block_content"
	if [ -z "$1" ]; then
		echo >&2 "hint: use -h to display option summary"
		exit 1
	fi

	cat <<- HELP
		summary:
		    -a text     Append text and newline at the end of selection
		    -c text     Change selected text
		    -d          Delete selected text
		    -i text     Insert text before selection
		    -x regex    Regular expression selecting content to replace
		    -y regex    Regular expression to split text into a selection range
		docs:
		    man rsub
	HELP
	exit 1
}

init() {
	if ! check_absolute_path "$target"; then
		>&2 echo "rsub: $target is not an absolute path"
		exit 1
	fi

	[ -f "$target" ] || {
		>&2 echo "rsub: file not found: $target"
		exit 3
	}

	source=$(mktemp rsub_XXXXXXXX)

	trap '' HUP
}

parse_args() {
	[ "x$1" = "x-h" ] && usage $1
	compat="Al:r:"
	while getopts Ada:c:i:l:r:x:y:z: arg; do
		OPTARG_ESC=$(echo "$OPTARG" | sed 's,\\,\\\\,g')
		case "$arg" in
			a) cmd_a="$OPTARG" ;;
			c) cmd_c="$OPTARG" ;;
			d) cmd_d="1" ;;
			i) cmd_i="$OPTARG" ;;
			x)
				[ $legacy_mode -eq 1 ] && usage
				[ $sel_xn -eq 0 ] && sel_x="$OPTARG_ESC"
				sel_xx="$OPTARG_ESC"
				sel_xn=$(($sel_xn + 1))
				;;
			y)
				[ $legacy_mode -eq 1 ] && usage
				[ $sel_yn -eq 0 ] && sel_y="$OPTARG_ESC"
				[ $sel_yn -eq 1 ] && sel_yy="$OPTARG_ESC"
				sel_yn=$(($sel_yn + 1))
				;;

			# compatibility with rset =< 3.5
			A)
				legacy_mode=2
				;;
			l)
				cmd_c="$OPTARG"
				[ $legacy_mode -eq 0 ] && legacy_mode=1
				;;
			r)
				sel_x="$OPTARG_ESC"
				sel_xx="$OPTARG_ESC"
				sel_xn=1
				;;
		esac
	done
	shift $(($OPTIND - 1))

	[ $# -eq 1 ] || usage
	[ $legacy_mode -eq 2 ] && cmd_a="$cmd_c"
	if [ $sel_xn -eq 0 ]; then
		[ -z "${cmd_a}${cmd_c}${cmd_d}${cmd_i}" ] || usage
	fi
	target=$1
}

check_diff_source_target() {
	[ -e "$target" ] && diff $RSUB_DIFF_ARGS "$target" $source || {
		cp $source "$target"
		ret=0
	}
}

replace_block() {
	# use cat(1) to read from STDIN
	cat <<-EOF > ${source}_b
	${RSUB_START}
	`cat`
	${RSUB_END}
	EOF

	awk -v m="$RSUB_START" -v n="$RSUB_END" -v block=${source}_b '
		$0 == m, $0 == n {
			if (!x) system("cat " block)
			x=1
			next
		}
		{ print }
		END {
			if (!x) system("cat " block)
		}
		' "$target" > $source
	rm ${source}_b
}

apply_edit_rules() {
	awk -v sel_x="$sel_x" -v sel_xx="$sel_xx" \
		-v sel_y="$sel_y" -v sel_yy="$sel_yy" \
		-v cmd_a="$cmd_a" \
		-v cmd_c="$cmd_c" \
		-v cmd_d="$cmd_d" \
		-v cmd_i="$cmd_i" '
	BEGIN {
		gsub("&", "\\\\&", cmd_c)
		gsub("&", "\\\\&", cmd_i)
		pass = 0
		found = 0
		range[1] = 0
		range[2] = 0
	}
	FNR == 1 {
		pass++
		if (pass == 2 && range[2] == 0)
			range[2] = NR - 1
	}
	pass == 1 {
		if (range[2] == 0) {
			if (range[1] > 0 && sel_yy && $0 ~ sel_yy) { range[2] = FNR - 1 }
			if (range[1] == 0 && sel_y && $0 ~ sel_y) { range[1] = FNR + 1 }
		}
	}
	pass == 2 {
		if (FNR >= range[1] && FNR <= range[2]) {
			if (sel_x && $0 ~ sel_x) {
				found = 1
				if (cmd_i) { sub(sel_xx, cmd_i "&", $0) }
				if (cmd_d) { sub(sel_xx, "", $0) }
				if (cmd_c) { sub(sel_xx, cmd_c, $0) }
			}
		}
		print

		if (found == 0 && FNR == range[2] && cmd_a && sel_x) {
			print cmd_a
			found = 1
		}
	}
	' "$target" "$target" > $source
}

check_absolute_path() {
	case $(dirname "$1") in
		/*) return 0
			;;
		*)  return 1
			;;
	esac
}

main "$@"
