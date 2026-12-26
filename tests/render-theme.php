<?php
/**
 * Theme render report — MANAGED by wp-harness-factory.
 *
 * Edits in this file are overwritten by the next harness update.
 *
 * Executed inside a WordPress target through WP-CLI (report class, never a
 * blocking gate step):
 *
 *   wp eval-file tests/render-theme.php
 *
 * Runs from the active theme checkout working directory (`tests/render-theme.php`
 * lives in the project). Renders templates/, parts/ and patterns/ through
 * `do_blocks()` and renders every custom block under blocks/ through a
 * synthetic block comment, capturing PHP warnings, notices, deprecations,
 * user errors and throwables with their file and line.
 *
 * Exit: 0 clean, 1 findings, 2 refusal (WordPress render functions
 * unavailable, theme not active, no render targets, symlink, unreadable).
 *
 * No `declare(strict_types=1)`: WP-CLI eval-file evaluates the file inside an
 * eval() wrapper where strict_types cannot be the first statement.
 */

if ( ! function_exists( 'do_blocks' )
	|| ! function_exists( 'get_stylesheet_directory' )
	|| ! function_exists( 'parse_blocks' ) ) {
	fwrite( STDERR, "ERROR render-theme WordPress render functions unavailable — run via wp eval-file in a WordPress target\n" );
	exit( 2 );
}

const WP_HARNESS_RENDER_DIRS = array( 'templates', 'parts', 'patterns' );
const WP_HARNESS_RENDER_MAX_FILES = 2000;

/**
 * Refuse to run (named, exit 2).
 *
 * @param string $message Refusal detail.
 * @return never
 */
function wp_harness_render_refuse( string $message ): void {
	fwrite( STDERR, 'ERROR render-theme ' . $message . "\n" );
	exit( 2 );
}

/**
 * Normalize a fragment for a finding line (single line, bounded).
 *
 * @param string $value Fragment text.
 * @return string
 */
function wp_harness_render_fragment( string $value ): string {
	$clean = trim( (string) preg_replace( '/\s+/', ' ', $value ) );
	if ( strlen( $clean ) > 120 ) {
		$clean = substr( $clean, 0, 117 ) . '...';
	}
	return $clean;
}

/**
 * Theme-relative or wp-relative path for an error file (no absolute leaks).
 *
 * @param string $file       Error file path.
 * @param string $theme_root Theme root realpath.
 * @return string
 */
function wp_harness_render_relative_path( string $file, string $theme_root ): string {
	$real = realpath( $file );
	if ( false === $real ) {
		$real = $file;
	}
	if ( str_starts_with( $real, $theme_root . '/' ) ) {
		return substr( $real, strlen( $theme_root ) + 1 );
	}
	$abspath = realpath( ABSPATH );
	if ( false !== $abspath && str_starts_with( $real, $abspath . '/' ) ) {
		return 'wp/' . substr( $real, strlen( $abspath ) + 1 );
	}
	return basename( $file );
}

/**
 * Collect regular `.html` / `.php` files under theme markup directories.
 *
 * @param string $root Theme root.
 * @return string[] Theme-relative paths, sorted.
 */
function wp_harness_render_collect_files( string $root ): array {
	$files = array();

	$walk = function ( string $relative_dir ) use ( &$walk, &$files, $root ): void {
		$path = $root . '/' . $relative_dir;
		if ( is_link( $path ) ) {
			wp_harness_render_refuse( 'symbolic links are not allowed: ' . $relative_dir );
		}
		if ( ! file_exists( $path ) ) {
			return;
		}
		if ( ! is_dir( $path ) ) {
			wp_harness_render_refuse( $relative_dir . ' is not a directory' );
		}
		$entries = scandir( $path );
		if ( false === $entries ) {
			wp_harness_render_refuse( 'cannot read ' . $relative_dir );
		}
		sort( $entries, SORT_STRING );
		foreach ( $entries as $entry ) {
			if ( '.' === $entry || '..' === $entry ) {
				continue;
			}
			$relative = $relative_dir . '/' . $entry;
			$absolute = $path . '/' . $entry;
			if ( is_link( $absolute ) ) {
				wp_harness_render_refuse( 'symbolic links are not allowed: ' . $relative );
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
				if ( count( $files ) > WP_HARNESS_RENDER_MAX_FILES ) {
					wp_harness_render_refuse( 'too many render targets (cap ' . WP_HARNESS_RENDER_MAX_FILES . ')' );
				}
			}
		}
	};

	foreach ( WP_HARNESS_RENDER_DIRS as $directory ) {
		$walk( $directory );
	}
	sort( $files, SORT_STRING );
	return $files;
}

/**
 * Collect blocks/<name>/block.json targets and validate their basic JSON.
 *
 * @param string $root     Theme root.
 * @param array  $findings Findings accumulator.
 * @return array<int, array{relative:string,name:string,dir:string}>
 */
function wp_harness_render_collect_blocks( string $root, array &$findings ): array {
	$blocks = array();
	$dir    = $root . '/blocks';
	if ( is_link( $dir ) ) {
		wp_harness_render_refuse( 'symbolic links are not allowed: blocks' );
	}
	if ( ! file_exists( $dir ) ) {
		return $blocks;
	}
	if ( ! is_dir( $dir ) ) {
		wp_harness_render_refuse( 'blocks is not a directory' );
	}
	$entries = scandir( $dir );
	if ( false === $entries ) {
		wp_harness_render_refuse( 'cannot read blocks' );
	}
	sort( $entries, SORT_STRING );
	foreach ( $entries as $entry ) {
		if ( '.' === $entry || '..' === $entry ) {
			continue;
		}
		$block_dir = $dir . '/' . $entry;
		if ( is_link( $block_dir ) ) {
			wp_harness_render_refuse( 'symbolic links are not allowed: blocks/' . $entry );
		}
		if ( ! is_dir( $block_dir ) ) {
			continue;
		}
		$block_json = $block_dir . '/block.json';
		$relative   = 'blocks/' . $entry . '/block.json';
		if ( is_link( $block_json ) ) {
			wp_harness_render_refuse( 'symbolic links are not allowed: ' . $relative );
		}
		if ( ! is_file( $block_json ) ) {
			continue;
		}
		$raw = file_get_contents( $block_json ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents -- WP-CLI payload reading a theme file in its disposable target.
		if ( false === $raw ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'cannot read block.json',
				'fragment' => '',
			);
			continue;
		}
		$data = json_decode( $raw, true );
		if ( JSON_ERROR_NONE !== json_last_error() || ! is_array( $data ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'invalid block.json: ' . ( JSON_ERROR_NONE !== json_last_error() ? json_last_error_msg() : 'expected a JSON object' ),
				'fragment' => wp_harness_render_fragment( $raw ),
			);
			continue;
		}
		if ( ! isset( $data['name'] ) || ! is_string( $data['name'] )
			|| ! preg_match( '/^[a-z][a-z0-9]*(?:-[a-z0-9]+)*\/[a-z][a-z0-9]*(?:-[a-z0-9]+)*$/', $data['name'] ) ) {
			$findings[] = array(
				'file'     => $relative,
				'line'     => 1,
				'message'  => 'invalid or missing block name',
				'fragment' => wp_harness_render_fragment( $raw ),
			);
			continue;
		}
		$blocks[] = array(
			'relative' => $relative,
			'name'     => $data['name'],
			'dir'      => 'blocks/' . $entry,
		);
	}
	return $blocks;
}

$wp_harness_render_root_real = realpath( dirname( __DIR__ ) );
if ( false === $wp_harness_render_root_real || ! is_dir( $wp_harness_render_root_real ) ) {
	wp_harness_render_refuse( 'theme root not found' );
}
if ( is_link( dirname( __DIR__ ) ) ) {
	wp_harness_render_refuse( 'theme root is a symbolic link' );
}
$wp_harness_render_active_real = realpath( get_stylesheet_directory() );
if ( false === $wp_harness_render_active_real
	|| $wp_harness_render_active_real !== $wp_harness_render_root_real ) {
	$active_name = false === $wp_harness_render_active_real
		? 'unknown'
		: basename( $wp_harness_render_active_real );
	wp_harness_render_refuse(
		'theme at ' . basename( $wp_harness_render_root_real ) . ' is not the active theme (active='
		. $active_name . '); activate the project theme in the disposable target first'
	);
}

$wp_harness_render_findings = array();
$wp_harness_render_files    = wp_harness_render_collect_files( $wp_harness_render_root_real );
$wp_harness_render_blocks   = wp_harness_render_collect_blocks( $wp_harness_render_root_real, $wp_harness_render_findings );
if ( empty( $wp_harness_render_files ) && empty( $wp_harness_render_blocks ) ) {
	wp_harness_render_refuse( 'no theme render targets found under templates/, parts/, patterns/ or blocks/' );
}

$wp_harness_render_context = '';
$wp_harness_render_seen    = array();
$wp_harness_render_add     = static function ( string $file, int $line, string $message, string $fragment = '' ) use ( &$wp_harness_render_findings, &$wp_harness_render_seen ): void {
	$key = $file . ':' . $line . ':' . $message;
	if ( isset( $wp_harness_render_seen[ $key ] ) ) {
		return;
	}
	$wp_harness_render_seen[ $key ] = true;
	$wp_harness_render_findings[]   = array(
		'file'     => $file,
		'line'     => $line,
		'message'  => $message,
		'fragment' => $fragment,
	);
};

$wp_harness_render_error_labels = array(
	E_WARNING           => 'PHP Warning',
	E_NOTICE            => 'PHP Notice',
	E_DEPRECATED        => 'PHP Deprecated',
	E_USER_WARNING      => 'PHP User Warning',
	E_USER_NOTICE       => 'PHP User Notice',
	E_USER_DEPRECATED   => 'PHP User Deprecated',
	E_USER_ERROR        => 'PHP User Error',
	E_RECOVERABLE_ERROR => 'PHP Recoverable Error',
);
$wp_harness_render_old_error_reporting = error_reporting( E_ALL );
$wp_harness_render_handler = static function ( int $errno, string $errstr, string $errfile, int $errline ) use ( &$wp_harness_render_error_labels, &$wp_harness_render_context, &$wp_harness_render_add, $wp_harness_render_root_real ): bool {
	if ( ! isset( $wp_harness_render_error_labels[ $errno ] ) ) {
		return false;
	}
	$label = $wp_harness_render_error_labels[ $errno ];
	$file  = wp_harness_render_relative_path( $errfile, $wp_harness_render_root_real );
	$where = '' !== $wp_harness_render_context ? ' (while rendering ' . $wp_harness_render_context . ')' : '';
	$wp_harness_render_add( $file, max( 1, $errline ), $label . ': ' . $errstr . $where );
	return true;
};
set_error_handler( $wp_harness_render_handler );

$wp_harness_render_throw = static function ( Throwable $error ) use ( &$wp_harness_render_context, &$wp_harness_render_add, $wp_harness_render_root_real ): void {
	$file  = wp_harness_render_relative_path( $error->getFile(), $wp_harness_render_root_real );
	$where = '' !== $wp_harness_render_context ? ' (while rendering ' . $wp_harness_render_context . ')' : '';
	$wp_harness_render_add(
		$file,
		max( 1, $error->getLine() ),
		'Uncaught ' . get_class( $error ) . ': ' . $error->getMessage() . $where
	);
};

foreach ( $wp_harness_render_files as $wp_harness_render_relative ) {
	$wp_harness_render_path = $wp_harness_render_root_real . '/' . $wp_harness_render_relative;
	$wp_harness_render_context = $wp_harness_render_relative;
	$markup = '';
	if ( str_ends_with( $wp_harness_render_relative, '.php' ) ) {
		ob_start();
		try {
			include $wp_harness_render_path;
			$markup = (string) ob_get_clean();
		} catch ( Throwable $error ) {
			ob_end_clean();
			$wp_harness_render_throw( $error );
			continue;
		}
	} else {
		$raw = file_get_contents( $wp_harness_render_path ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents -- WP-CLI payload reading a theme file in its disposable target.
		if ( false === $raw ) {
			wp_harness_render_refuse( 'cannot read ' . $wp_harness_render_relative );
		}
		$markup = $raw;
	}
	try {
		do_blocks( $markup );
	} catch ( Throwable $error ) {
		$wp_harness_render_throw( $error );
	}
}

foreach ( $wp_harness_render_blocks as $wp_harness_render_block ) {
	$wp_harness_render_context = $wp_harness_render_block['dir'];
	$markup                    = '<!-- wp:' . $wp_harness_render_block['name'] . ' /-->';
	try {
		do_blocks( $markup );
	} catch ( Throwable $error ) {
		$wp_harness_render_throw( $error );
	}
}
restore_error_handler();
error_reporting( $wp_harness_render_old_error_reporting );

usort(
	$wp_harness_render_findings,
	static function ( array $left, array $right ): int {
		return array( $left['file'], $left['line'], $left['message'], $left['fragment'] )
			<=> array( $right['file'], $right['line'], $right['message'], $right['fragment'] );
	}
);

if ( empty( $wp_harness_render_findings ) ) {
	fwrite(
		STDOUT,
		sprintf(
			"theme render: clean (files=%d blocks=%d errors=0)\n",
			count( $wp_harness_render_files ),
			count( $wp_harness_render_blocks )
		)
	);
	exit( 0 );
}

fwrite( STDERR, 'theme render: ' . count( $wp_harness_render_findings ) . " finding(s)\n" );
foreach ( $wp_harness_render_findings as $wp_harness_render_finding ) {
	$wp_harness_render_line = '  ' . $wp_harness_render_finding['file'] . ':' . $wp_harness_render_finding['line']
		. '  ' . $wp_harness_render_finding['message'];
	if ( '' !== $wp_harness_render_finding['fragment'] ) {
		$wp_harness_render_line .= ' (fragment: "' . $wp_harness_render_finding['fragment'] . '")';
	}
	fwrite( STDERR, $wp_harness_render_line . "\n" );
}
exit( 1 );
