<?php
/**
 * Anti-tautology check — MANAGED by wp-harness-factory.
 *
 * Edits in this file are overwritten by the next harness update.
 *
 * A test that cannot fail is worse than no test, because it still reports
 * coverage. This scanner bans the constructs that make a test structurally
 * incapable of failing. It uses PHP's own tokenizer, so it has no dependency
 * and cannot disagree with the PHP that runs the suite.
 *
 * Ported from the legacy harness scanner (wave W5.3); the detection logic is
 * unchanged except one documented fix (see the expectException arm below),
 * and the identifiers are namespaced for the factory.
 *
 * Usage: php tests/check-antipatterns.php [paths...]
 * Exit:  0 clean, 1 findings.
 */

declare( strict_types=1 );

const WP_HARNESS_LITERAL_ASSERTIONS = array(
	'assertTrue',
	'assertFalse',
	'assertNull',
	'assertNotNull',
);

const WP_HARNESS_BOOLEANS = array( 'true', 'false', 'null' );

/**
 * Names that mean "this test did not run".
 */
const WP_HARNESS_SKIPPERS = array( 'markTestSkipped', 'markTestIncomplete' );

$wp_harness_paths = array_slice( $argv, 1 );
if ( empty( $wp_harness_paths ) ) {
	$wp_harness_paths = array( 'tests' );
}

$wp_harness_files = array();
foreach ( $wp_harness_paths as $wp_harness_path ) {
	if ( is_file( $wp_harness_path ) ) {
		$wp_harness_files[] = $wp_harness_path;
		continue;
	}
	if ( ! is_dir( $wp_harness_path ) ) {
		continue;
	}
	$wp_harness_iterator = new RecursiveIteratorIterator(
		new RecursiveDirectoryIterator( $wp_harness_path, FilesystemIterator::SKIP_DOTS )
	);
	foreach ( $wp_harness_iterator as $wp_harness_file ) {
		if ( $wp_harness_file->isFile() && 'php' === strtolower( $wp_harness_file->getExtension() ) ) {
			$wp_harness_files[] = $wp_harness_file->getPathname();
		}
	}
}

/**
 * Split a token stream into per-call argument lists.
 *
 * @param array<int, array{0:int,1:string,2:int}|string> $tokens Token stream.
 * @param int                                            $start  Index of the opening parenthesis.
 * @return array{args: array<int, string>, end: int}
 */
function wp_harness_call_arguments( array $tokens, int $start ): array {
	$depth = 0;
	$args  = array( array() );
	$count = count( $tokens );
	$index = $start;

	for ( ; $index < $count; $index++ ) {
		$token = $tokens[ $index ];
		$text  = is_array( $token ) ? $token[1] : $token;

		if ( '(' === $text || '[' === $text || '{' === $text ) {
			++$depth;
			if ( 1 === $depth ) {
				continue;
			}
		} elseif ( ')' === $text || ']' === $text || '}' === $text ) {
			--$depth;
			if ( 0 === $depth ) {
				break;
			}
		}

		if ( 1 === $depth && ',' === $text ) {
			$args[] = array();
			continue;
		}

		$args[ count( $args ) - 1 ][] = trim( $text );
	}

	return array(
		'args' => array_map(
			static function ( array $parts ): string {
				return trim( implode( '', $parts ) );
			},
			$args
		),
		'end'  => $index,
	);
}

/**
 * Whether any enclosing block was opened by a `catch`.
 *
 * Walked over the whole depth stack rather than the innermost level, so an
 * assertion nested inside an `if` that lives inside a `catch` is still caught.
 *
 * @param array<int, bool> $in_catch Depth-indexed catch markers.
 * @param int              $depth    Current brace depth.
 * @return bool
 */
function wp_harness_inside_catch( array $in_catch, int $depth ): bool {
	for ( $level = 1; $level <= $depth; $level++ ) {
		if ( ! empty( $in_catch[ $level ] ) ) {
			return true;
		}
	}
	return false;
}

$wp_harness_findings = array();

// Tokenize every file once; the pre-pass and the main scan both read this map.
$wp_harness_tokens_by_file = array();
foreach ( $wp_harness_files as $wp_harness_file ) {
	$wp_harness_source = file_get_contents( $wp_harness_file ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents -- Standalone CLI checker: WordPress is never loaded here, so WP_Filesystem does not exist. This is the whole point of the file.
	if ( false === $wp_harness_source ) {
		continue;
	}
	$wp_harness_tokens_by_file[ $wp_harness_file ] = token_get_all( $wp_harness_source );
}

// Pre-pass for the expectException arm: line numbers of expectExceptionMessage
// calls and of function declarations, both in token order (ascending lines).
//
// Deviation from the legacy scanner, documented: the legacy arm compared the
// SECOND call argument of expectException(), but PHPUnit's expectException()
// takes a single argument — the message travels through a separate
// expectExceptionMessage() call — so the legacy arm would flag every
// legitimate usage (a latent over-block, never triggered on the legacy project,
// which carries zero expectException calls at its HEAD; verified by git grep).
// A gate that fires wrongly is a gate people route around, so this port keeps
// the intent — an expectation with no message anywhere in its test method
// passes for the wrong reason — without the false positives: an expectException
// call is flagged only when no expectExceptionMessage call appears later in
// the same method (before the next function declaration).
$wp_harness_message_lines  = array();
$wp_harness_function_lines = array();
foreach ( $wp_harness_tokens_by_file as $wp_harness_file => $wp_harness_tokens ) {
	$wp_harness_count = count( $wp_harness_tokens );
	for ( $wp_harness_i = 0; $wp_harness_i < $wp_harness_count; $wp_harness_i++ ) {
		$wp_harness_token = $wp_harness_tokens[ $wp_harness_i ];
		if ( ! is_array( $wp_harness_token ) ) {
			continue;
		}
		if ( T_FUNCTION === $wp_harness_token[0] ) {
			$wp_harness_function_lines[ $wp_harness_file ][] = $wp_harness_token[2];
			continue;
		}
		if ( T_STRING !== $wp_harness_token[0] || 'expectExceptionMessage' !== $wp_harness_token[1] ) {
			continue;
		}
		$wp_harness_next = $wp_harness_i + 1;
		while ( $wp_harness_next < $wp_harness_count ) {
			$wp_harness_peek = $wp_harness_tokens[ $wp_harness_next ];
			if ( is_array( $wp_harness_peek ) && in_array( $wp_harness_peek[0], array( T_WHITESPACE, T_COMMENT, T_DOC_COMMENT ), true ) ) {
				++$wp_harness_next;
				continue;
			}
			break;
		}
		if ( $wp_harness_next < $wp_harness_count
			&& '(' === ( is_array( $wp_harness_tokens[ $wp_harness_next ] ) ? $wp_harness_tokens[ $wp_harness_next ][1] : $wp_harness_tokens[ $wp_harness_next ] ) ) {
			$wp_harness_message_lines[ $wp_harness_file ][] = $wp_harness_token[2];
		}
	}
}

/**
 * Whether an expectException call at $line has a message later in its method.
 *
 * @param string $second_arg     Second call argument, when the caller passes one.
 * @param int    $line           Line of the expectException call.
 * @param array  $message_lines  Lines of expectExceptionMessage calls in the file.
 * @param array  $function_lines Lines of function declarations in the file.
 * @return bool
 */
function wp_harness_expectation_has_message( string $second_arg, int $line, array $message_lines, array $function_lines ): bool {
	if ( '' !== $second_arg ) {
		return true;
	}
	$next_function = PHP_INT_MAX;
	foreach ( $function_lines as $function_line ) {
		if ( $function_line > $line ) {
			$next_function = $function_line;
			break;
		}
	}
	foreach ( $message_lines as $message_line ) {
		if ( $message_line > $line && $message_line < $next_function ) {
			return true;
		}
	}
	return false;
}

foreach ( $wp_harness_tokens_by_file as $wp_harness_file => $wp_harness_tokens ) {
	$wp_harness_count = count( $wp_harness_tokens );

	$wp_harness_depth         = 0;
	$wp_harness_in_catch      = array();
	$wp_harness_pending_catch = false;

	for ( $wp_harness_i = 0; $wp_harness_i < $wp_harness_count; $wp_harness_i++ ) {
		$wp_harness_token = $wp_harness_tokens[ $wp_harness_i ];
		$wp_harness_text  = is_array( $wp_harness_token ) ? $wp_harness_token[1] : $wp_harness_token;
		$wp_harness_line  = is_array( $wp_harness_token ) ? $wp_harness_token[2] : 0;

		// `try` and `catch` are their own token types, not T_STRING, so they
		// have to be handled before the identifier check below. The flag is
		// applied to the *next* opening brace, because that brace is the block
		// body: setting it at the keyword itself would be wiped by the brace.
		if ( is_array( $wp_harness_token )
			&& ( T_TRY === $wp_harness_token[0] || T_CATCH === $wp_harness_token[0] ) ) {
			$wp_harness_pending_catch = ( T_CATCH === $wp_harness_token[0] );
			continue;
		}

		if ( '{' === $wp_harness_text ) {
			++$wp_harness_depth;
			$wp_harness_in_catch[ $wp_harness_depth ] = $wp_harness_pending_catch;
			$wp_harness_pending_catch              = false;
			continue;
		}
		if ( '}' === $wp_harness_text ) {
			unset( $wp_harness_in_catch[ $wp_harness_depth ] );
			--$wp_harness_depth;
			continue;
		}

		if ( ! is_array( $wp_harness_token ) || T_STRING !== $wp_harness_token[0] ) {
			continue;
		}

		$wp_harness_name = $wp_harness_token[1];

		$wp_harness_next = $wp_harness_i + 1;
		while ( $wp_harness_next < $wp_harness_count ) {
			$wp_harness_peek = $wp_harness_tokens[ $wp_harness_next ];
			if ( is_array( $wp_harness_peek ) && in_array( $wp_harness_peek[0], array( T_WHITESPACE, T_COMMENT, T_DOC_COMMENT ), true ) ) {
				++$wp_harness_next;
				continue;
			}
			break;
		}
		if ( $wp_harness_next >= $wp_harness_count ) {
			continue;
		}
		$wp_harness_opener = $wp_harness_tokens[ $wp_harness_next ];
		if ( '(' !== ( is_array( $wp_harness_opener ) ? $wp_harness_opener[1] : $wp_harness_opener ) ) {
			continue;
		}

		$wp_harness_call      = wp_harness_call_arguments( $wp_harness_tokens, $wp_harness_next );
		$wp_harness_arguments = $wp_harness_call['args'];
		$wp_harness_first     = strtolower( $wp_harness_arguments[0] ?? '' );

		if ( in_array( $wp_harness_name, WP_HARNESS_LITERAL_ASSERTIONS, true )
			&& in_array( $wp_harness_first, WP_HARNESS_BOOLEANS, true ) ) {
			$wp_harness_findings[] = sprintf(
				'%s:%d  %s( %s ) — asserting on a literal can never fail',
				$wp_harness_file,
				$wp_harness_line,
				$wp_harness_name,
				$wp_harness_first
			);
		}

		if ( in_array( $wp_harness_name, WP_HARNESS_SKIPPERS, true ) && '' === $wp_harness_first ) {
			$wp_harness_findings[] = sprintf(
				'%s:%d  %s() with no reason — a skipped test is not a passing test',
				$wp_harness_file,
				$wp_harness_line,
				$wp_harness_name
			);
		}

		if ( 'expectException' === $wp_harness_name
			&& ! wp_harness_expectation_has_message(
				$wp_harness_arguments[1] ?? '',
				$wp_harness_line,
				$wp_harness_message_lines[ $wp_harness_file ] ?? array(),
				$wp_harness_function_lines[ $wp_harness_file ] ?? array()
			) ) {
			$wp_harness_findings[] = sprintf(
				'%s:%d  expectException() with no message in its test method — an over-broad expectation passes for the wrong reason',
				$wp_harness_file,
				$wp_harness_line
			);
		}

		if ( 0 === strpos( $wp_harness_name, 'assert' ) && wp_harness_inside_catch( $wp_harness_in_catch, $wp_harness_depth ) ) {
			$wp_harness_findings[] = sprintf(
				'%s:%d  %s() inside a catch block — the assertion cannot distinguish success from failure',
				$wp_harness_file,
				$wp_harness_line,
				$wp_harness_name
			);
		}
	}
}

// This block reports to STDOUT/STDERR through PHP's own functions. The script
// runs before WordPress is loaded — that is what makes it usable as a
// pre-commit gate — so WP_Filesystem and wp_remote_get() do not exist here.
// The sniff is disabled for the reporting block rather than for the file, so a
// real file-system mistake introduced elsewhere is still caught.
// phpcs:disable WordPress.WP.AlternativeFunctions.file_system_operations_fwrite -- Standalone CLI checker, WordPress is never loaded.

if ( empty( $wp_harness_findings ) ) {
	fwrite( STDOUT, "anti-tautology: clean\n" );
	exit( 0 );
}

fwrite( STDERR, 'anti-tautology: ' . count( $wp_harness_findings ) . " finding(s)\n" );
foreach ( $wp_harness_findings as $wp_harness_finding ) {
	fwrite( STDERR, '  ' . $wp_harness_finding . "\n" );
}
fwrite( STDERR, "\nRewrite the assertion so that it fails when the behaviour changes.\n" );
// phpcs:enable WordPress.WP.AlternativeFunctions.file_system_operations_fwrite
exit( 1 );
