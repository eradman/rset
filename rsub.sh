#!/bin/sh
# rsub
# A helper utility for rset(1)
# Substitute lines in a file or append if not found

set_defaults() {
	ret=1       # global exit status
	append=1    # set to 0 to append text in line-replace mode
	match_ln=0  # compatibility mode
	match_xn=0  # number of -x filters
	match_y=""
	match_x=""
	match_xx=""
	match_c=""
	match_d=""
	match_i=""
	: ${RSUB_START:="# start managed block"}
	: ${RSUB_END:="# end managed block"}
	: ${RSUB_DIFF_ARGS:="-U 2"}
}

main() {
	set_defaults
	parse_args "$@"
	init

	if [ $match_xn -eq 0 ]; then
		replace_block
	else
		replace_line
	fi

	# Source file exists: check the difference between source and target
	check_diff_source_target

	rm -f $source
	exit $ret
}

usage() {
	>&2 echo "release: ${release}"
	>&2 echo "usage: rsub -x regex [-x regex] [-y regex] [-c text] [-i text] [-d]"
	>&2 echo "usage: rsub target < block_content"
	if [ -z "$1" ]; then
		echo >&2 "hint: use -h to display option summary"
		exit 1
	fi

	cat <<- HELP
		summary:
		    -x regex    Regular expression matching content to replace
		    -y regex    Regular expression matching content to preserve
		    -c text     Change text for match
		    -i text     Text to insert before match
		    -d          Delete text for match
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
	while getopts dc:i:x:y:Al:r: arg; do
		case "$arg" in
			x)
				[ $match_ln -eq 1 ] && usage
				[ $match_xn -eq 0 ] && match_x="$OPTARG"
				match_xx="$OPTARG"
				match_xn=$(($match_xn + 1))
				;;
			c) match_c="$OPTARG" ;;
			d) match_d="1" ;;
			i) match_i="$OPTARG" ;;
			y) match_y="$OPTARG" ;;

			# compatibility with rset =< 3.5
			A) append=0 ;;
			l)
				match_c="$OPTARG"
				match_ln=1
				;;
			r)
				match_x="$OPTARG"
				match_xx="$OPTARG"
				match_ln=1
				match_xn=1
				;;
		esac
	done
	shift $(($OPTIND - 1))
	[ $# -eq 1 ] || usage
	if [ $match_xn -eq 0 ]; then
		[ -z "${match_y}${match_c}${match_d}${match_i}" ] || usage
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

replace_line() {
	awk -v append=$append \
		-v match_y="$match_y" \
		-v match_x="$match_x" -v match_xx="$match_xx" \
		-v match_c="$match_c" \
		-v match_d="$match_d" \
		-v match_i="$match_i" '
	BEGIN {
		gsub("&", "\\\\&", match_c)
		gsub("&", "\\\\&", match_i)
	}
	$0 ~ match_x {
		append += 1
		a = $0
		b = ""

		if (match_y) match($0, match_y)
		if (match_y && RLENGTH > 0) {
			a = substr($0, 0, RSTART-1)
			b = substr($0, RSTART, length($0))
			if (match_i) print "match_y"
		}

		if (match_c) { sub(match_xx, match_c, a); }
		if (match_d) { sub(match_xx, "", a); }
		if (match_i) { sub(match_xx, match_i "&", a); }
		print a b
		next
	}
	{ print }
	END {
		if (append == 0) print match_c
	}
	' "$target" > $source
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
