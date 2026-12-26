<?php
/**
 * Block markup / roundtrip / block.json check — MANAGED by wp-harness-factory.
 *
 * Edits in this file are overwritten by the next harness update.
 *
 * Executed inside a WordPress target through WP-CLI:
 *
 *   wp eval-file tests/check-blocks.php
 *
 * Runs from the theme checkout working directory (`tests/check-blocks.php`
 * lives in the project). Uses the official WordPress block parser
 * (`WP_Block_Parser`, `parse_blocks()`, `serialize_blocks()`) — never a
 * reimplementation.
 *
 * Checks:
 *   - block comments under templates/, parts/, patterns/ (`.html` and `.php`;
 *     a leading PHP pattern header is masked with newlines so reported line
 *     numbers stay exact): malformed / unrecognized block comments,
 *     malformed attributes JSON, unbalanced nesting;
 *   - canonical roundtrip: serialize_blocks(parse_blocks($content)) must be
 *     byte-identical to the source content;
 *   - blocks/<name>/block.json: valid JSON object and required fields
 *     (apiVersion 3, name, title, category, textdomain, supports; render file
 *     exists when declared).
 *
 * Exit: 0 clean, 1 findings (including "no block markup found"), 2 refusal
 * (parser unavailable, no files to check, symlink, unreadable theme).
 *
 * No `declare(strict_types=1)` here: WP-CLI `eval-file` evaluates the file
 * inside an eval() wrapper where strict_types cannot be the first statement.
 */

if ( ! function_exists( 'parse_blocks' )
	|| ! function_exists( 'serialize_blocks' )
	|| ! class_exists( 'WP_Block_Parser' ) ) {
	fwrite( STDERR, "ERROR check-blocks WordPress block parser unavailable — run via wp eval-file in a WordPress target\n" );
	exit( 2 );
}

const WP_HARNESS_BLOCKS_DIRS = array( 'templates', 'parts', 'patterns' );
const WP_HARNESS_BLOCKS_MAX_FILES = 2000;

/**
 * Refuse to run (named, exit 2).
 *
 * @param string $message Refusal detail.
 * @return never
 */
function wp_harness_blocks_refuse( string $message ): void {
	fwrite( STDERR, 'ERROR check-blocks ' . $message . "\n" );
	exit( 2 );
}

/**
 * Normalize a fragment for a finding line (single line, bounded).
 *
 * @param string $value Fragment text.
 * @return string
 */
function wp_harness_blocks_fragment( string $value ): string {
	$clean = trim( (string) preg_replace( '/\s+/', ' ', $value ) );
	if ( strlen( $clean ) > 120 ) {
		$clean = substr( $clean, 0, 117 ) . '...';
	}
	return $clean;
}

/**
 * Line number (1-based) for a byte offset.
 *
 * @param string $content Source content.
 * @param int    $offset  Byte offset.
 * @return int
 */
function wp_harness_blocks_line_at( string $content, int $offset ): int {
	if ( $offset <= 0 ) {
		return 1;
	}
	return substr_count( substr( $content, 0, $offset ), "\n" ) + 1;
}

/**
 * Replace a leading PHP header with newline-preserving blanks (patterns).
 *
 * @param string $content Raw file bytes.
 * @return string
 */
function wp_harness_blocks_mask_php_header( string $content ): string {
	if ( ! preg_match( '/^\s*<\?php/', $content ) ) {
		return $content;
	}
	$close = strpos( $content, '?>' );
	if ( false === $close ) {
		return $content;
	}
	$prefix = substr( $content, 0, $close + 2 );
	$masked = preg_replace( '/[^\n]/', '', $prefix );
	return (string) $masked . substr( $content, $close + 2 );
}

/**
 * Collect regular `.html` / `.php` files under theme markup directories.
 *
 * @param string $root Theme root.
 * @return string[] Theme-relative paths, sorted.
 */
function wp_harness_blocks_collect_files( string $root ): array {
	$files = array();

	$walk = function ( string $relative_dir ) use ( &$walk, &$files, $root ): void {
		$path = $root . '/' . $relative_dir;
		if ( is_link( $path ) ) {
			wp_harness_blocks_refuse( 'symbolic links are not allowed: ' . $relative_dir );
		}
		if ( ! file_exists( $path ) ) {
			return;
		}
		if ( ! is_dir( $path ) ) {
			wp_harness_blocks_refuse( $relative_dir . ' is not a directory' );
		}
		$entries = scandir( $path );
		if ( false === $entries ) {
			wp_harness_blocks_refuse( 'cannot read ' . $relative_dir );
		}
		sort( $entries, SORT_STRING );
		foreach ( $entries as $entry ) {
			if ( '.' === $entry || '..' === $entry ) {
				continue;
			}
			$relative = $relative_dir . '/' . $entry;
			$absolute = $path . '/' . $entry;
			if ( is_link( $absolute ) ) {
				wp_harness_blocks_refuse( 'symbolic links are not allowed: ' . $relative );
			}
			if ( is_dir( $absolute ) ) {
				$walk( $relative );
				continue;
			}
			if ( ! is_file( $absolute ) ) {
				continue;
			}
			$extension = strtolower( pathinfo( $entry, PATHINFO_EXTENSION ) );
			if ( 'html' === $extension || 'php' === $extension ) {
				$files[] = $relative;
				if ( count( $files ) > WP_HARNESS_BLOCKS_MAX_FILES ) {
					wp_harness_blocks_refuse( 'too many files to check (cap ' . WP_HARNESS_BLOCKS_MAX_FILES . ')' );
				}
			}
		}
	};

	foreach ( WP_HARNESS_BLOCKS_DIRS as $directory ) {
		$walk( $directory );
	}
	sort( $files, SORT_STRING );
	return $files;
}

/**
 * Collect official WP_Block_Parser tokens with byte offsets.
 *
 * @param string $content Markup.
 * @return array<int, array{0:string,1:?string,2:?array,3:int,4:int}>
 */
function wp_harness_blocks_tokens( string $content ): array {
	$parser         = new WP_Block_Parser();
	$parser->document = $content;
	$parser->offset   = 0;
	$tokens           = array();
	while ( true ) {
		$token = $parser->next_token();
		if ( 'no-more-tokens' === $token[0] ) {
			break;
		}
		$tokens[] = $token;
		$next     = (int) $token[3] + (int) $token[4];
		if ( $next <= $parser->offset ) {
			break;
		}
		$parser->offset = $next;
	}
	return $tokens;
}

/**
 * Count non-freeform blocks recursively.
 *
 * @param array<int, array<string, mixed>> $blocks Parsed blocks.
 * @return int
 */
function wp_harness_blocks_count( array $blocks ): int {
	$count = 0;
	foreach ( $blocks as $block ) {
		if ( ! empty( $block['blockName'] ) ) {
			$count += 1;
		}
		if ( ! empty( $block['innerBlocks'] ) && is_array( $block['innerBlocks'] ) ) {
			$count += wp_harness_blocks_count( $block['innerBlocks'] );
		}
	}
	return $count;
}

/**
 * Check one markup file (tokens/nesting, malformed comments, roundtrip).
 *
 * @param string $relative Theme-relative path.
 * @param string $content  File content (PHP header masked if needed).
 * @param array  $findings Findings accumulator.
 * @return int Parsed block count.
 */
function wp_harness_blocks_check_markup( string $relative, string $content, array &$findings ): int {
	$tokens       = wp_harness_blocks_tokens( $content );
	$token_starts = array();
	foreach ( $tokens as $token ) {
		$token_starts[ (int) $token[3] ] = true;
	}

	// Every block-like comment must be recognized by the official tokenizer.
	if ( preg_match_all( '/<!--/s', $content, $comment_starts, PREG_OFFSET_CAPTURE ) ) {
		foreach ( $comment_starts[0] as $match ) {
			$offset = (int) $match[1];
			if ( isset( $token_starts[ $offset ] ) ) {
				continue;
			}
			$snippet = substr( $content, $offset, 240 );
			if ( ! preg_match( '/^<!--\s*\/?wp:/', $snippet ) ) {
				continue;
			}
			$line       = wp_harness_blocks_line_at( $content, $offset );
			$fragment   = wp_harness_blocks_fragment( substr( $snippet, 0, strpos( $snippet, '-->' ) !== false ? strpos( $snippet, '-->' ) + 3 : strlen( $snippet ) ) );
			$findings[] = array(
				'file'     => $relative,
				'line'     => $line,
				'message'  => 'malformed WordPress block comment',
				'fragment' => $fragment,
			);
		}
	}

	// Invalid JSON attributes: the official tokenizer yields null attrs.
	foreach ( $tokens as $token ) {
		$type = $token[0];
		if ( ( 'block-opener' === $type || 'void-block' === $type ) && null === $token[2] ) {
			$offset     = (int) $token[3];
			$length     = (int) $token[4];
			$findings[] = array(
				'file'     => $relative,
				'line'     => wp_harness_blocks_line_at( $content, $offset ),
				'message'  => 'malformed WordPress block attributes JSON',
				'fragment' => wp_harness_blocks_fragment( substr( $content, $offset, $length ) ),
			);
		}
	}

	// Balanced nesting (closers match the most recent opener).
	$stack = array();
	foreach ( $tokens as $token ) {
		$type = $token[0];
		if ( 'block-opener' === $type ) {
			$stack[] = array(
				'name'   => (string) $token[1],
				'offset' => (int) $token[3],
			);
			continue;
		}
		if ( 'block-closer' !== $type ) {
			continue;
		}
		$offset     = (int) $token[3];
		$length     = (int) $token[4];
		$name       = (string) $token[1];
		$fragment   = wp_harness_blocks_fragment( substr( $content, $offset, $length ) );
		if ( empty( $stack ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => wp_harness_blocks_line_at( $content, $offset ),
				'message'  => 'unexpected closing WordPress block ' . $name,
				'fragment' => $fragment,
			);
			continue;
		}
		$top = array_pop( $stack );
		if ( $top['name'] !== $name ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => wp_harness_blocks_line_at( $content, $offset ),
				'message'  => 'mismatched closing WordPress block ' . $name . ' (expected ' . $top['name'] . ')',
				'fragment' => $fragment,
			);
		}
	}
	foreach ( $stack as $unclosed ) {
		$offset     = (int) $unclosed['offset'];
		$findings[] = array(
			'file'     => $relative,
			'line'     => wp_harness_blocks_line_at( $content, $offset ),
			'message'  => 'unclosed WordPress block ' . $unclosed['name'],
			'fragment' => wp_harness_blocks_fragment( substr( $content, $offset, 120 ) ),
		);
	}

	// Canonical roundtrip using the official parser/serializer.
	$parsed     = parse_blocks( $content );
	$serialized = serialize_blocks( $parsed );
	if ( $serialized !== $content ) {
		$source_lines = explode( "\n", $content );
		$round_lines  = explode( "\n", $serialized );
		$max_lines    = max( count( $source_lines ), count( $round_lines ) );
		$line         = 1;
		$fragment     = '';
		for ( $index = 0; $index < $max_lines; $index++ ) {
			$source_line = $source_lines[ $index ] ?? null;
			$round_line  = $round_lines[ $index ] ?? null;
			if ( $source_line !== $round_line ) {
				$line     = $index + 1;
				$fragment = null === $source_line ? (string) $round_line : (string) $source_line;
				break;
			}
		}
		$findings[] = array(
			'file'     => $relative,
			'line'     => $line,
			'message'  => 'roundtrip drift: serialize_blocks(parse_blocks(content)) differs from the source',
			'fragment' => wp_harness_blocks_fragment( $fragment ),
		);
	}

	return wp_harness_blocks_count( $parsed );
}

/**
 * Validate one block.json file.
 *
 * @param string $root      Theme root.
 * @param string $relative  Theme-relative path.
 * @param array  $findings  Findings accumulator.
 */
function wp_harness_blocks_check_block_json( string $root, string $relative, array &$findings ): void {
	$path = $root . '/' . $relative;
	if ( is_link( $path ) ) {
		wp_harness_blocks_refuse( 'symbolic links are not allowed: ' . $relative );
	}
	$raw = file_get_contents( $path ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents -- WP-CLI payload reading a theme file in its disposable target.
	if ( false === $raw ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'cannot read block.json',
			'fragment' => '',
		);
		return;
	}
	$data = json_decode( $raw, true );
	if ( JSON_ERROR_NONE !== json_last_error() ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'invalid JSON: ' . json_last_error_msg(),
			'fragment' => wp_harness_blocks_fragment( $raw ),
		);
		return;
	}
	$object = json_decode( $raw );
	if ( ! is_object( $object ) ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'block.json must be a JSON object',
			'fragment' => wp_harness_blocks_fragment( $raw ),
		);
		return;
	}

	$required = array( 'apiVersion', 'name', 'title', 'category', 'textdomain', 'supports' );
	foreach ( $required as $field ) {
		if ( ! array_key_exists( $field, $data ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'missing required field "' . $field . '"',
				'fragment' => '',
			);
		}
	}
	if ( array_key_exists( 'apiVersion', $data )
		&& ( ! is_int( $data['apiVersion'] ) || 3 !== $data['apiVersion'] ) ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'invalid required field "apiVersion" (expected integer 3)',
			'fragment' => wp_harness_blocks_fragment( (string) wp_json_encode( $data['apiVersion'] ) ),
		);
	}
	foreach ( array( 'name', 'title', 'category', 'textdomain' ) as $field ) {
		if ( array_key_exists( $field, $data )
			&& ( ! is_string( $data[ $field ] ) || '' === trim( $data[ $field ] ) ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'invalid required field "' . $field . '" (expected non-empty string)',
				'fragment' => '',
			);
		}
	}
	if ( isset( $data['name'] ) && is_string( $data['name'] )
		&& ! preg_match( '/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*\/[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/', $data['name'] ) ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'invalid required field "name" (expected namespace/name)',
			'fragment' => wp_harness_blocks_fragment( $data['name'] ),
		);
	}
	if ( array_key_exists( 'supports', $data ) && ! is_array( $data['supports'] ) ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'invalid required field "supports" (expected object)',
			'fragment' => '',
		);
	}
	if ( array_key_exists( 'editorScript', $data )
		&& ( ! is_string( $data['editorScript'] ) || '' === trim( $data['editorScript'] ) ) ) {
		$findings[] = array(
			'file'     => $relative,
			'line'     => 1,
			'message'  => 'invalid field "editorScript" (expected non-empty string)',
			'fragment' => '',
		);
	}
	if ( array_key_exists( 'render', $data ) ) {
		if ( ! is_string( $data['render'] ) || '' === trim( $data['render'] ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'invalid field "render" (expected non-empty string)',
				'fragment' => '',
			);
		} elseif ( str_starts_with( $data['render'], 'file:' ) ) {
			$render_relative = substr( $data['render'], 5 );
			$block_dir       = dirname( $path );
			$render_path     = $block_dir . '/' . $render_relative;
			if ( ! is_file( $render_path ) || is_link( $render_path ) ) {
				$findings[] = array(
					'file'     => $relative,
					'line'     => 1,
					'message'  => 'render file missing or not a regular file: ' . $render_relative,
					'fragment' => wp_harness_blocks_fragment( $data['render'] ),
				);
			}
		}
	}
}

$wp_harness_blocks_root = realpath( dirname( __DIR__ ) );
if ( false === $wp_harness_blocks_root || ! is_dir( $wp_harness_blocks_root ) ) {
	wp_harness_blocks_refuse( 'theme root not found' );
}
if ( is_link( dirname( __DIR__ ) ) ) {
	wp_harness_blocks_refuse( 'theme root is a symbolic link' );
}

$wp_harness_blocks_files = wp_harness_blocks_collect_files( $wp_harness_blocks_root );
$wp_harness_blocks_block_json_files = array();
$wp_harness_blocks_dir = $wp_harness_blocks_root . '/blocks';
if ( is_link( $wp_harness_blocks_dir ) ) {
	wp_harness_blocks_refuse( 'symbolic links are not allowed: blocks' );
}
if ( file_exists( $wp_harness_blocks_dir ) ) {
	if ( ! is_dir( $wp_harness_blocks_dir ) ) {
		wp_harness_blocks_refuse( 'blocks is not a directory' );
	}
	$entries = scandir( $wp_harness_blocks_dir );
	if ( false === $entries ) {
		wp_harness_blocks_refuse( 'cannot read blocks' );
	}
	sort( $entries, SORT_STRING );
	foreach ( $entries as $entry ) {
		if ( '.' === $entry || '..' === $entry ) {
			continue;
		}
		$block_dir = $wp_harness_blocks_dir . '/' . $entry;
		if ( is_link( $block_dir ) ) {
			wp_harness_blocks_refuse( 'symbolic links are not allowed: blocks/' . $entry );
		}
		if ( ! is_dir( $block_dir ) ) {
			continue;
		}
		$block_json = $block_dir . '/block.json';
		if ( is_link( $block_json ) ) {
			wp_harness_blocks_refuse( 'symbolic links are not allowed: blocks/' . $entry . '/block.json' );
		}
		if ( is_file( $block_json ) ) {
			$wp_harness_blocks_block_json_files[] = 'blocks/' . $entry . '/block.json';
		}
	}
}
$wp_harness_blocks_block_json_files = array_values( array_unique( $wp_harness_blocks_block_json_files ) );
sort( $wp_harness_blocks_block_json_files, SORT_STRING );

if ( empty( $wp_harness_blocks_files ) ) {
	wp_harness_blocks_refuse( 'no files to check under templates/, parts/, patterns/' );
}

$wp_harness_blocks_findings = array();
$wp_harness_blocks_count    = 0;
foreach ( $wp_harness_blocks_files as $wp_harness_blocks_relative ) {
	$wp_harness_blocks_path = $wp_harness_blocks_root . '/' . $wp_harness_blocks_relative;
	$wp_harness_blocks_raw  = file_get_contents( $wp_harness_blocks_path ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents -- WP-CLI payload reading a theme file in its disposable target.
	if ( false === $wp_harness_blocks_raw ) {
		wp_harness_blocks_refuse( 'cannot read ' . $wp_harness_blocks_relative );
	}
	$wp_harness_blocks_content = str_ends_with( $wp_harness_blocks_relative, '.php' )
		? wp_harness_blocks_mask_php_header( $wp_harness_blocks_raw )
		: $wp_harness_blocks_raw;
	$wp_harness_blocks_count  += wp_harness_blocks_check_markup(
		$wp_harness_blocks_relative,
		$wp_harness_blocks_content,
		$wp_harness_blocks_findings
	);
}
foreach ( $wp_harness_blocks_block_json_files as $wp_harness_blocks_relative ) {
	wp_harness_blocks_check_block_json(
		$wp_harness_blocks_root,
		$wp_harness_blocks_relative,
		$wp_harness_blocks_findings
	);
}
if ( 0 === $wp_harness_blocks_count ) {
	$wp_harness_blocks_findings[] = array(
		'file'     => 'theme',
		'line'     => 1,
		'message'  => 'no block markup found in templates/, parts/, patterns/ (parsed 0 blocks from ' . count( $wp_harness_blocks_files ) . ' file(s))',
		'fragment' => '',
	);
}

usort(
	$wp_harness_blocks_findings,
	static function ( array $left, array $right ): int {
		return array( $left['file'], $left['line'], $left['message'], $left['fragment'] )
			<=> array( $right['file'], $right['line'], $right['message'], $right['fragment'] );
	}
);

if ( empty( $wp_harness_blocks_findings ) ) {
	fwrite(
		STDOUT,
		sprintf(
			"blocks check: clean (files=%d blocks=%d block_json=%d)\n",
			count( $wp_harness_blocks_files ),
			$wp_harness_blocks_count,
			count( $wp_harness_blocks_block_json_files )
		)
	);
	exit( 0 );
}

fwrite( STDERR, 'blocks check: ' . count( $wp_harness_blocks_findings ) . " finding(s)\n" );
foreach ( $wp_harness_blocks_findings as $wp_harness_blocks_finding ) {
	$wp_harness_blocks_line = '  ' . $wp_harness_blocks_finding['file'] . ':' . $wp_harness_blocks_finding['line']
		. '  ' . $wp_harness_blocks_finding['message'];
	if ( '' !== $wp_harness_blocks_finding['fragment'] ) {
		$wp_harness_blocks_line .= ' (fragment: "' . $wp_harness_blocks_finding['fragment'] . '")';
	}
	fwrite( STDERR, $wp_harness_blocks_line . "\n" );
}
exit( 1 );
