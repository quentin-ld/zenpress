<?php
/**
 * PHPUnit bootstrap and dev-only WordPress test-cache validation.
 *
 * Loads wordpress-tests-lib and real WordPress, then the project-owned
 * product loader (tests/bootstrap-project.php, seed). There is no unit-suite
 * fallback and no WordPress function stubbing.
 *
 * @package wp-harness
 */

declare(strict_types=1);

/** Throw a safe, actionable validation error. */
function wp_harness_test_fail(string $message): void {
	throw new RuntimeException($message);
}

/** Write a dev-tool diagnostic without exposing configuration values. */
function wp_harness_test_diagnostic(string $message): void {
	file_put_contents('php://stderr', $message . "\n", FILE_APPEND);
}

/** Dedicated prerelease refusal so the API parser can relay only a fixed message. */
final class Wp_Harness_Test_Prerelease_Refused extends RuntimeException {
}

/** Return the fixed stable-only prerelease refusal shared by every entry point. */
function wp_harness_test_prerelease_refusal_message(): string {
	return 'Beta/RC WordPress versions are refused until immutable upstream archives are available.';
}

/** Return the single canonical identity for a tagged stable WordPress version. */
function wp_harness_test_canonical_version(string $version): string {
	if (preg_match('/\A([0-9]+)\.([0-9]+)\z/', $version, $matches)) {
		return $matches[1] . '.' . $matches[2];
	}
	if (preg_match('/\A([0-9]+)\.([0-9]+)\.([0-9]+)\z/', $version, $matches)) {
		return '0' === $matches[3] ? $matches[1] . '.' . $matches[2] : $version;
	}
	if (preg_match('/\A[0-9]+\.[0-9]+(?:\.[0-9]+)?-(?:beta|RC)[0-9]+\z/', $version)) {
		throw new Wp_Harness_Test_Prerelease_Refused(wp_harness_test_prerelease_refusal_message());
	}
	wp_harness_test_fail('Unsupported WordPress version. Use one tagged stable version in x.y or x.y.z form; beta/RC are refused until immutable upstream archives are available.');
}

/** Return the immutable wordpress-develop ref for a tagged stable version. */
function wp_harness_test_develop_ref(string $version): string {
	$canonical = wp_harness_test_canonical_version($version);
	if (1 === preg_match('/\A[0-9]+\.[0-9]+\z/', $canonical)) {
		return $canonical . '.0';
	}
	return $canonical;
}

/** Run a command without a shell and return status, stdout and stderr. */
function wp_harness_test_command(array $command): array {
	$process = proc_open(
		$command,
		array(
			0 => array('pipe', 'r'),
			1 => array('pipe', 'w'),
			2 => array('pipe', 'w'),
		),
		$pipes
	);
	if (!is_resource($process)) {
		wp_harness_test_fail('Unable to execute required command: ' . $command[0]);
	}
	fclose($pipes[0]);
	$stdout = stream_get_contents($pipes[1]);
	$stderr = stream_get_contents($pipes[2]);
	fclose($pipes[1]);
	fclose($pipes[2]);
	$status = proc_close($process);
	return array($status, $stdout, $stderr);
}

/** Query the actual site version; no environment-provided site version is trusted. */
function wp_harness_test_site_version(string $plugin_root): string {
	$site_root = dirname($plugin_root, 3);
	list($status, $stdout, $stderr) = wp_harness_test_command(
		array('wp', 'core', 'version', '--path=' . $site_root)
	);
	if (0 !== $status || !is_string($stdout) || !preg_match('/\A([^\r\n]+)\r?\n?\z/', $stdout, $matches)) {
		$detail = is_string($stderr) && '' !== trim($stderr) ? ' ' . trim($stderr) : '';
		wp_harness_test_fail('Unable to query wp core version for the site.' . $detail);
	}
	return wp_harness_test_canonical_version($matches[1]);
}

/** Return environment knobs that could alter the WordPress test library. */
function wp_harness_test_lib_knobs(): array {
	return array(
		'WP_TESTS_SKIP_INSTALL',
		'WP_MULTISITE',
		'WP_TESTS_MULTISITE',
		'WP_TESTS_SKIP_UPLOADS_CONSTANT',
		'WP_TESTS_UPLOADS_RUN_ID',
		'GITHUB_EVENT_NAME',
		'GITHUB_REF',
	);
}

/** Return whether an env value is literal under the restricted grammar. */
function wp_harness_test_env_literal(string $value): bool {
	if (1 === preg_match('/\A[A-Za-z0-9_.\/:+,@%=-]*\z/', $value)) {
		return true;
	}
	$length = strlen($value);
	if ($length < 2) {
		return false;
	}
	$quote = $value[0];
	if (("'" !== $quote && '"' !== $quote) || substr($value, -1) !== $quote) {
		return false;
	}
	$inner = substr($value, 1, -1);
	if (false !== strpos($inner, $quote)) {
		return false;
	}
	return '"' !== $quote || false === strpos($inner, '\\');
}

/** Enforce the literal-only env-file grammar and forbidden persistent names. */
function wp_harness_test_env_file_policy(string $plugin_root): void {
	$env_file = $plugin_root . '/.config/wp-tests.env';
	if (!file_exists($env_file) && !is_link($env_file)) {
		return;
	}
	if (!is_file($env_file) || is_link($env_file)) {
		wp_harness_test_fail('.config/wp-tests.env must be a regular non-symlink file.');
	}
	$lines = file($env_file, FILE_IGNORE_NEW_LINES);
	if (false === $lines) {
		wp_harness_test_fail('Unable to read .config/wp-tests.env policy.');
	}
	$forbidden = array_fill_keys(array_merge(array('WP_HARNESS_ALLOW_WP_VERSION_MISMATCH'), wp_harness_test_lib_knobs()), true);
	foreach ($lines as $index => $line) {
		$line_number = $index + 1;
		$trimmed = trim($line);
		if ('' === $trimmed || str_starts_with($trimmed, '#')) {
			continue;
		}
		if (preg_match('/\A\s*export\s+([A-Za-z_][A-Za-z0-9_]*(?:\s+[A-Za-z_][A-Za-z0-9_]*)*)\s*\z/', $line, $matches)) {
			$names = preg_split('/\s+/', $matches[1]);
			foreach ($names as $name) {
				if (isset($forbidden[$name])) {
					wp_harness_test_fail("Active export of $name in .config/wp-tests.env is refused on line $line_number.");
				}
			}
			continue;
		}
		if (!preg_match('/\A\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)=(.*)\z/', $line, $matches)) {
			wp_harness_test_fail("Unsupported active shell syntax in .config/wp-tests.env on line $line_number; use only literal assignments, comments or export names.");
		}
		$name = $matches[1];
		$value = $matches[2];
		if (isset($forbidden[$name])) {
			wp_harness_test_fail("Active $name assignment in .config/wp-tests.env is refused on line $line_number; use only an explicit per-invocation policy where documented.");
		}
		$single_quoted = strlen($value) >= 2 && "'" === $value[0] && "'" === substr($value, -1)
			&& false === strpos(substr($value, 1, -1), "'");
		if (1 === preg_match('/[\x00-\x1F\x7F]/', $value)
			|| (!$single_quoted && 1 === preg_match('/[`$]/', $value))) {
			wp_harness_test_fail("Dynamic or control characters in .config/wp-tests.env are refused on line $line_number; dollar signs and backticks are literal only inside single quotes.");
		}
		$literal = wp_harness_test_env_literal($value);
		if (!$literal) {
			wp_harness_test_fail("Non-literal or unsupported value in .config/wp-tests.env on line $line_number; quote literal values and do not use expansion or inline comments.");
		}
	}
}

/** Refuse persistent policy overrides and sanitize per-invocation test-lib knobs. */
function wp_harness_test_environment(string $plugin_root): void {
	wp_harness_test_env_file_policy($plugin_root);
	foreach (wp_harness_test_lib_knobs() as $name) {
		if (false !== getenv($name)) {
			wp_harness_test_diagnostic("Warning: unsetting per-invocation $name for deterministic integration tests.");
			putenv($name);
		}
		unset($_ENV[$name], $_SERVER[$name]);
	}
	$opt_in = getenv('WP_HARNESS_ALLOW_WP_VERSION_MISMATCH');
	if (false !== $opt_in && !in_array($opt_in, array('', 'false', 'true'), true)) {
		wp_harness_test_fail('WP_HARNESS_ALLOW_WP_VERSION_MISMATCH must be exactly true when used per invocation.');
	}
}

/** Return canonical, confined and pairwise-disjoint cache paths. */
function wp_harness_test_cache_paths(string $plugin_root): array {
	$cache_parent = $plugin_root . '/.cache';
	$cache_lexical = $cache_parent . '/wp-tests';
	if (is_link($cache_parent) || is_link($cache_lexical)) {
		wp_harness_test_fail('.cache and .cache/wp-tests must not be symbolic links.');
	}
	$cache_root = realpath($cache_lexical);
	if (false === $cache_root || $cache_root !== $cache_lexical || !is_dir($cache_root)) {
		wp_harness_test_fail('The test cache is absent or is not a canonical real directory; run the installer first.');
	}
	$paths = array();
	foreach (array('TMPDIR', 'WP_TESTS_DIR', 'WP_CORE_DIR') as $name) {
		$value = getenv($name);
		if (!is_string($value) || '' === $value || !str_starts_with($value, '/')) {
			wp_harness_test_fail("$name must be an absolute canonical path inside .cache/wp-tests.");
		}
		$resolved = realpath($value);
		if (false === $resolved || $resolved !== $value || !is_dir($resolved)) {
			wp_harness_test_fail("$name must name an existing canonical directory.");
		}
		if (!str_starts_with($resolved, $cache_root . '/')) {
			wp_harness_test_fail("$name must stay inside $cache_root.");
		}
		$paths[$name] = $resolved;
	}
	$names = array_keys($paths);
	for ($i = 0; $i < 3; $i++) {
		for ($j = $i + 1; $j < 3; $j++) {
			$a = $paths[$names[$i]];
			$b = $paths[$names[$j]];
			if ($a === $b || str_starts_with($a, $b . '/') || str_starts_with($b, $a . '/')) {
				wp_harness_test_fail('TMPDIR, WP_TESTS_DIR and WP_CORE_DIR must be pairwise disjoint.');
			}
		}
	}
	return array($cache_root, $paths['TMPDIR'], $paths['WP_TESTS_DIR'], $paths['WP_CORE_DIR']);
}

/** Refuse symlinks and every special file type anywhere below the cache root. */
function wp_harness_test_assert_cache_entries(string $cache_root): void {
	try {
		$directory = new RecursiveDirectoryIterator($cache_root, FilesystemIterator::SKIP_DOTS);
		$iterator = new RecursiveIteratorIterator($directory, RecursiveIteratorIterator::SELF_FIRST);
		foreach ($iterator as $item) {
			$path = $item->getPathname();
			if ($item->isLink()) {
				wp_harness_test_fail("Symbolic links are not allowed in the test cache: $path");
			}
			if (!$item->isDir() && !$item->isFile()) {
				wp_harness_test_fail("Special file types are not allowed in the test cache: $path");
			}
		}
	} catch (RuntimeException $exception) {
		throw $exception;
	} catch (Throwable $exception) {
		wp_harness_test_fail('Unable to inspect the test cache: ' . $exception->getMessage());
	}
}

/** Require an existing regular, non-symlink file at its canonical path. */
function wp_harness_test_regular_file(string $path, string $label): void {
	if (!is_file($path) || is_link($path) || realpath($path) !== $path) {
		wp_harness_test_fail("$label must be a regular non-symlink file at its canonical path: $path");
	}
}

/** Read $wp_version from core without loading WordPress. */
function wp_harness_test_core_version(string $core_dir): string {
	$version_file = $core_dir . '/wp-includes/version.php';
	wp_harness_test_regular_file($version_file, 'WordPress version file');
	$reader = static function (string $__version_file): ?string {
		include $__version_file;
		return isset($wp_version) && is_string($wp_version) ? $wp_version : null;
	};
	$version = $reader($version_file);
	if (null === $version) {
		wp_harness_test_fail('Unable to read $wp_version from the cached WordPress core.');
	}
	return wp_harness_test_canonical_version($version);
}

/** Return true for an identifier-start byte. */
function wp_harness_test_identifier_start(string $char): bool {
	return 1 === preg_match('/[A-Za-z_]/', $char) || ord($char) >= 128;
}

/** Return true for an identifier-part byte. */
function wp_harness_test_identifier_part(string $char): bool {
	return wp_harness_test_identifier_start($char) || 1 === preg_match('/[0-9]/', $char);
}

/**
 * Tokenize the small static PHP subset accepted in wp-tests-config.php.
 * Comments are ignored; strings remain tokens so definitions inside comments
 * or strings cannot satisfy or bypass the ABSPATH and mode checks.
 */
function wp_harness_test_config_tokens(string $code): array {
	$tokens = array();
	$length = strlen($code);
	$i = 0;
	while ($i < $length) {
		$char = $code[$i];
		if (false !== strpos(" \t\n\r\0\x0B", $char)) {
			$i++;
			continue;
		}
		if (0 === strncasecmp(substr($code, $i, 5), '<?php', 5) || '?>' === substr($code, $i, 2) || '<?=' === substr($code, $i, 3) || '<?' === substr($code, $i, 2)) {
			if (0 === strncasecmp(substr($code, $i, 5), '<?php', 5)) {
				$i += 5;
			} else {
				$i += '<?=' === substr($code, $i, 3) ? 3 : 2;
			}
			continue;
		}
		if ('/' === $char && '/' === substr($code, $i + 1, 1)) {
			$newline = strpos($code, "\n", $i + 2);
			$i = false === $newline ? $length : $newline + 1;
			continue;
		}
		if ('#' === $char) {
			if ('[' === substr($code, $i + 1, 1)) {
				wp_harness_test_fail('PHP attributes in wp-tests-config.php are not supported.');
			}
			$newline = strpos($code, "\n", $i + 1);
			$i = false === $newline ? $length : $newline + 1;
			continue;
		}
		if ('/' === $char && '*' === substr($code, $i + 1, 1)) {
			$end = strpos($code, '*/', $i + 2);
			if (false === $end) {
				wp_harness_test_fail('Unclosed comment in wp-tests-config.php.');
			}
			$i = $end + 2;
			continue;
		}
		if ("'" === $char || '"' === $char) {
			$quote = $char;
			$value = '';
			$closed = false;
			$i++;
			while ($i < $length) {
				$char = $code[$i];
				if ($char === $quote) {
					$closed = true;
					$i++;
					break;
				}
				if ('\\' === $char) {
					if ($i + 1 >= $length) {
						wp_harness_test_fail('Unclosed escape in wp-tests-config.php string.');
					}
					$next = $code[$i + 1];
					if ("'" === $quote) {
						$value .= ("\\" === $next || "'" === $next) ? $next : '\\' . $next;
						$i += 2;
						continue;
					}
					$escapes = array('n' => "\n", 'r' => "\r", 't' => "\t", 'v' => "\x0B", 'e' => "\x1B", 'f' => "\f", '\\' => '\\', '$' => '$', '"' => '"');
					if (!array_key_exists($next, $escapes)) {
						wp_harness_test_fail('Unsupported escape in wp-tests-config.php double-quoted string.');
					}
					$value .= $escapes[$next];
					$i += 2;
					continue;
				}
				if ('"' === $quote && '$' === $char) {
					wp_harness_test_fail('Dynamic double-quoted strings in wp-tests-config.php are not supported.');
				}
				$value .= $char;
				$i++;
			}
			if (!$closed) {
				wp_harness_test_fail('Unclosed string in wp-tests-config.php.');
			}
			$tokens[] = array('type' => 'string', 'value' => $value);
			continue;
		}
		if ('`' === $char || '<<<' === substr($code, $i, 3)) {
			wp_harness_test_fail('Shell execution and heredoc syntax in wp-tests-config.php are not supported.');
		}
		if (wp_harness_test_identifier_start($char)) {
			$start = $i;
			$i++;
			while ($i < $length && wp_harness_test_identifier_part($code[$i])) {
				$i++;
			}
			$tokens[] = array('type' => 'identifier', 'value' => substr($code, $start, $i - $start));
			continue;
		}
		if ('$' === $char && $i + 1 < $length && wp_harness_test_identifier_start($code[$i + 1])) {
			$start = $i;
			$i += 2;
			while ($i < $length && wp_harness_test_identifier_part($code[$i])) {
				$i++;
			}
			$tokens[] = array('type' => 'variable', 'value' => substr($code, $start, $i - $start));
			continue;
		}
		$tokens[] = array('type' => 'symbol', 'value' => $char);
		$i++;
	}
	return $tokens;
}

/** Validate static config, required definitions, table prefix and ABSPATH. */
function wp_harness_test_config_abspath(string $config_file, string $core_dir): string {
	wp_harness_test_regular_file($config_file, 'wp-tests-config.php');
	$code = file_get_contents($config_file);
	if (!is_string($code) || '' === $code || false !== strpos($code, "\0")) {
		wp_harness_test_fail('wp-tests-config.php is empty, unreadable or contains a NUL byte.');
	}
	$tokens = wp_harness_test_config_tokens($code);
	$forbidden = array_fill_keys(
		array('if', 'elseif', 'else', 'endif', 'switch', 'while', 'for', 'foreach', 'function', 'class', 'interface', 'trait', 'enum', 'try', 'catch', 'finally', 'match', 'eval', 'assert', 'include', 'include_once', 'require', 'require_once', 'const'),
		true
	);
	foreach ($tokens as $token) {
		if ('identifier' === $token['type'] && isset($forbidden[strtolower($token['value'])])) {
			wp_harness_test_fail('Conditional, included or dynamically declared wp-tests-config.php syntax is refused; use a static config with one literal ABSPATH.');
		}
	}
	$mode_constants = array_fill_keys(array('WP_RUN_CORE_TESTS', 'WP_TESTS_MULTISITE', 'MULTISITE', 'WP_TESTS_CONFIG_FILE_PATH', 'WP_TESTS_PHPUNIT_POLYFILLS_PATH'), true);
	$definitions = array();
	$abspath = null;
	$abspath_count = 0;
	$count = count($tokens);
	for ($i = 0; $i < $count; $i++) {
		$token = $tokens[$i];
		if ('identifier' !== $token['type'] || 'define' !== strtolower($token['value'])) {
			continue;
		}
		$i++;
		if ($i >= $count || '(' !== $tokens[$i]['value']) {
			wp_harness_test_fail('Malformed define() in wp-tests-config.php.');
		}
		$i++;
		if ($i >= $count || 'string' !== $tokens[$i]['type']) {
			wp_harness_test_fail('Dynamic constant names in wp-tests-config.php are refused.');
		}
		$name = $tokens[$i]['value'];
		$i++;
		if ($i >= $count || ',' !== $tokens[$i]['value']) {
			wp_harness_test_fail("Malformed define($name) in wp-tests-config.php.");
		}
		$i++;
		$expression = array();
		$depth = 0;
		$closed = false;
		for (; $i < $count; $i++) {
			$value = $tokens[$i]['value'];
			if (')' === $value && 0 === $depth) {
				$closed = true;
				break;
			}
			if ('(' === $value) {
				$depth++;
			} elseif (')' === $value) {
				$depth--;
			}
			$expression[] = $tokens[$i];
		}
		if (!$closed || $i + 1 >= $count || ';' !== $tokens[$i + 1]['value']) {
			wp_harness_test_fail("Unclosed define($name) in wp-tests-config.php.");
		}
		if (isset($mode_constants[$name])) {
			wp_harness_test_fail("Active $name definition in wp-tests-config.php is refused for deterministic single-site plugin integration tests.");
		}
		$definitions[$name][] = $expression;
		if ('ABSPATH' === $name) {
			$abspath_count++;
			if (1 !== count($expression) || 'string' !== $expression[0]['type']) {
				wp_harness_test_fail('ABSPATH must be exactly one static string literal.');
			}
			$abspath = $expression[0]['value'];
		}
		$i++;
	}
	if (1 !== $abspath_count || !is_string($abspath)) {
		wp_harness_test_fail('wp-tests-config.php must contain exactly one literal ABSPATH definition.');
	}
	if ($abspath !== $core_dir && $abspath !== $core_dir . '/') {
		wp_harness_test_fail('ABSPATH must equal the canonical WP_CORE_DIR modulo one optional trailing slash.');
	}

	$required_constants = array('DB_NAME', 'DB_USER', 'DB_PASSWORD', 'DB_HOST', 'WP_TESTS_DOMAIN', 'WP_TESTS_EMAIL', 'WP_TESTS_TITLE', 'WP_PHP_BINARY');
	foreach ($required_constants as $name) {
		if (!isset($definitions[$name]) || 1 !== count($definitions[$name])) {
			wp_harness_test_fail("wp-tests-config.php must contain exactly one static $name definition.");
		}
		$expression = $definitions[$name][0];
		if (1 !== count($expression) || 'string' !== $expression[0]['type']) {
			wp_harness_test_fail("$name must be exactly one static string literal.");
		}
		$value = $expression[0]['value'];
		if ('DB_PASSWORD' !== $name && '' === $value) {
			wp_harness_test_fail("$name must not be empty.");
		}
		if ('DB_NAME' === $name && 1 !== preg_match('/\A[A-Za-z0-9_]+\z/', $value)) {
			wp_harness_test_fail('DB_NAME in wp-tests-config.php must match [A-Za-z0-9_]+.');
		}
		if ('WP_PHP_BINARY' === $name && 'php' !== $value) {
			wp_harness_test_fail("WP_PHP_BINARY must be exactly 'php' in the DDEV integration config.");
		}
	}

	$prefix_count = 0;
	$prefix_value = null;
	for ($i = 0; $i < $count; $i++) {
		if ('variable' !== $tokens[$i]['type'] || '$table_prefix' !== $tokens[$i]['value']) {
			continue;
		}
		$prefix_count++;
		if ($i + 3 >= $count || '=' !== $tokens[$i + 1]['value'] || 'string' !== $tokens[$i + 2]['type'] || ';' !== $tokens[$i + 3]['value']) {
			wp_harness_test_fail('$table_prefix must be exactly one static assignment.');
		}
		$prefix_value = $tokens[$i + 2]['value'];
		$i += 3;
	}
	if (1 !== $prefix_count || 'wptests_' !== $prefix_value) {
		wp_harness_test_fail("wp-tests-config.php must contain exactly one \$table_prefix = 'wptests_'; assignment to protect site tables.");
	}
	return $abspath;
}

/** Validate core, test-lib and config artifacts against one resolved version. */
function wp_harness_test_artifacts(string $core_dir, string $tests_dir, string $resolved_version): void {
	foreach (array($core_dir . '/wp-settings.php' => 'WordPress core', $core_dir . '/wp-includes/version.php' => 'WordPress version file', $tests_dir . '/includes/functions.php' => 'WordPress test functions', $tests_dir . '/includes/bootstrap.php' => 'WordPress test bootstrap', $tests_dir . '/wp-tests-config.php' => 'wp-tests-config.php') as $path => $label) {
		wp_harness_test_regular_file($path, $label);
	}
	foreach (array($core_dir . '/wp-includes', $tests_dir . '/includes', $tests_dir . '/data') as $directory) {
		if (!is_dir($directory) || is_link($directory) || realpath($directory) !== $directory) {
			wp_harness_test_fail("Required test-cache directory is missing or not canonical: $directory");
		}
	}
	$actual_version = wp_harness_test_core_version($core_dir);
	if ($actual_version !== $resolved_version) {
		wp_harness_test_fail("Cached core version $actual_version does not match resolved version $resolved_version.");
	}
	wp_harness_test_config_abspath($tests_dir . '/wp-tests-config.php', $core_dir);
}

/** Read one exact canonical stamp, including exactly one trailing newline. */
function wp_harness_test_stamp(string $path): string {
	wp_harness_test_regular_file($path, 'Version stamp');
	$raw = file_get_contents($path);
	if (!is_string($raw) || !str_ends_with($raw, "\n")) {
		wp_harness_test_fail("Version stamp must contain exactly RESOLVED_VERSION plus one newline: $path");
	}
	$version = substr($raw, 0, -1);
	if ('' === $version || false !== strpos($version, "\n") || false !== strpos($version, "\r") || wp_harness_test_canonical_version($version) !== $version) {
		wp_harness_test_fail("Version stamp is not one exact canonical version: $path");
	}
	return $version;
}

/** Validate a complete installed pair before its stamps are written. */
function wp_harness_test_validate_install(string $plugin_root, string $resolved_version): array {
	$resolved_version = wp_harness_test_canonical_version($resolved_version);
	wp_harness_test_environment($plugin_root);
	list($cache_root, $tmp_dir, $tests_dir, $core_dir) = wp_harness_test_cache_paths($plugin_root);
	wp_harness_test_assert_cache_entries($cache_root);
	wp_harness_test_artifacts($core_dir, $tests_dir, $resolved_version);
	return array($cache_root, $tmp_dir, $tests_dir, $core_dir);
}

/** Validate stamps, artifacts, config consumer and exact-site policy. */
function wp_harness_test_validate_pair(string $plugin_root, ?string $expected_version = null): array {
	wp_harness_test_environment($plugin_root);
	list($cache_root, $tmp_dir, $tests_dir, $core_dir) = wp_harness_test_cache_paths($plugin_root);
	wp_harness_test_assert_cache_entries($cache_root);
	$core_stamp = wp_harness_test_stamp($core_dir . '/.wp-harness-version');
	$tests_stamp = wp_harness_test_stamp($tests_dir . '/.wp-harness-version');
	if ($core_stamp !== $tests_stamp) {
		wp_harness_test_fail('Core and test-suite version stamps differ.');
	}
	$resolved_version = $core_stamp;
	if (null !== $expected_version && wp_harness_test_canonical_version($expected_version) !== $resolved_version) {
		wp_harness_test_fail("Requested version $expected_version does not match the stamped pair $resolved_version; use a fresh empty cache for another version.");
	}
	wp_harness_test_artifacts($core_dir, $tests_dir, $resolved_version);
	$site_version = wp_harness_test_site_version($plugin_root);
	$opt_in = getenv('WP_HARNESS_ALLOW_WP_VERSION_MISMATCH');
	if ($site_version !== $resolved_version && 'true' !== $opt_in) {
		wp_harness_test_fail("Site version $site_version does not match test core $resolved_version. Reinstall at the site version or set WP_HARNESS_ALLOW_WP_VERSION_MISMATCH=true for this invocation only.");
	}
	return array($resolved_version, $site_version, $cache_root, $tmp_dir, $tests_dir, $core_dir);
}

/** Validate archive member types, paths, root and required payloads before extraction. */
function wp_harness_test_validate_archive(string $archive, string $expected_root, string $kind): void {
	if (!is_file($archive) || is_link($archive) || filesize($archive) <= 0) {
		wp_harness_test_fail("Downloaded archive is missing, empty or a symlink: $archive");
	}
	list($names_status, $names_stdout, $names_stderr) = wp_harness_test_command(array('tar', '--quoting-style=escape', '-tzf', $archive));
	list($verbose_status, $verbose_stdout, $verbose_stderr) = wp_harness_test_command(array('tar', '--quoting-style=escape', '-tvzf', $archive));
	if (0 !== $names_status || 0 !== $verbose_status || !is_string($names_stdout) || !is_string($verbose_stdout) || '' === $names_stdout || '' === $verbose_stdout) {
		wp_harness_test_fail('Downloaded archive is not a readable tar.gz file. ' . trim($names_stderr . ' ' . $verbose_stderr));
	}
	$names = explode("\n", rtrim($names_stdout, "\n"));
	$verbose = explode("\n", rtrim($verbose_stdout, "\n"));
	if (count($names) !== count($verbose)) {
		wp_harness_test_fail('Unable to align archive names with member types; archive is refused.');
	}
	$required = 'core' === $kind
		? array('wp-settings.php', 'wp-includes/version.php')
		: array('tests/phpunit/includes/functions.php', 'tests/phpunit/includes/bootstrap.php', 'tests/phpunit/data');
	$seen = array();
	foreach ($names as $index => $name) {
		$type = substr($verbose[$index], 0, 1);
		if ('-' !== $type && 'd' !== $type) {
			wp_harness_test_fail("Archive link or special member is refused: $name");
		}
		if ('' === $name || str_starts_with($name, '/') || 1 === preg_match('/[\x00-\x1F\x7F\\\\]/', $name)) {
			wp_harness_test_fail('Archive member has an unsafe or unsupported path.');
		}
		$normalized = rtrim($name, '/');
		$parts = explode('/', $normalized);
		foreach ($parts as $part) {
			if ('' === $part || '.' === $part || '..' === $part) {
				wp_harness_test_fail("Archive member has an unsafe path: $name");
			}
		}
		$root = array_shift($parts);
		if ($root !== $expected_root) {
			wp_harness_test_fail("Archive member is outside expected root $expected_root: $name");
		}
		$seen[implode('/', $parts)] = true;
	}
	foreach ($required as $path) {
		if (!isset($seen[$path])) {
			wp_harness_test_fail("Archive is missing required payload: $path");
		}
	}
}

/** Return the rename-invariant cache fingerprint used for intra-run revalidation. */
function wp_harness_test_cache_fingerprint(string $cache_root): string {
	if (is_link($cache_root) || !is_dir($cache_root) || realpath($cache_root) !== $cache_root) {
		wp_harness_test_fail('Cache root must be a real canonical directory for fingerprinting.');
	}
	$entries = array();
	try {
		$directory = new RecursiveDirectoryIterator($cache_root, FilesystemIterator::SKIP_DOTS);
		$iterator = new RecursiveIteratorIterator($directory, RecursiveIteratorIterator::SELF_FIRST);
		foreach ($iterator as $item) {
			$path = $item->getPathname();
			$stat = lstat($path);
			if (false === $stat) {
				wp_harness_test_fail("Unable to stat cache entry: $path");
			}
			$entry = array(
				'path' => str_replace(DIRECTORY_SEPARATOR, '/', substr($path, strlen($cache_root) + 1)),
				'mode' => sprintf('%04o', $stat['mode'] & 07777),
			);
			if ($item->isLink()) {
				$entry['type'] = 'symlink';
				$entry['target'] = readlink($path);
			} elseif ($item->isDir()) {
				$entry['type'] = 'directory';
			} elseif ($item->isFile()) {
				$entry['type'] = 'file';
				$entry['size'] = $stat['size'];
				$entry['sha256'] = hash_file('sha256', $path);
			} else {
				wp_harness_test_fail("Unsupported special file type in cache: $path");
			}
			$entries[] = $entry;
		}
	} catch (RuntimeException $exception) {
		throw $exception;
	} catch (Throwable $exception) {
		wp_harness_test_fail('Unable to fingerprint the test cache: ' . $exception->getMessage());
	}
	usort($entries, static function (array $a, array $b): int {
		return strcmp($a['path'], $b['path']);
	});
	$manifest = '';
	foreach ($entries as $entry) {
		ksort($entry, SORT_STRING);
		$json = json_encode($entry, JSON_UNESCAPED_SLASHES);
		if (!is_string($json)) {
			wp_harness_test_fail('Unable to encode a cache fingerprint entry.');
		}
		$manifest .= $json . "\n";
	}
	return hash('sha256', $manifest);
}

/* Included by the installer as a function library; no side effects in that mode. */
$wp_harness_test_script = isset($_SERVER['SCRIPT_FILENAME']) && is_string($_SERVER['SCRIPT_FILENAME']) ? $_SERVER['SCRIPT_FILENAME'] : '';
$wp_harness_test_direct = '' !== $wp_harness_test_script && realpath($wp_harness_test_script) === __FILE__;
$wp_harness_test_phpunit = defined('PHPUNIT_COMPOSER_INSTALL')
	|| defined('PHPUNIT_VERSION')
	|| class_exists('PHPUnit\\Runner\\Version', false)
	|| class_exists('PHPUnit\\TextUI\\Application', false)
	|| isset($GLOBALS['__PHPUNIT_BOOTSTRAP']);
if (!$wp_harness_test_direct && !$wp_harness_test_phpunit) {
	return;
}

if (!in_array(PHP_SAPI, array('cli', 'phpdbg'), true)) {
	wp_harness_test_diagnostic('The integration bootstrap requires CLI PHP.');
	exit(1);
}

$wp_harness_test_argv = isset($_SERVER['argv']) && is_array($_SERVER['argv']) ? $_SERVER['argv'] : array();
$wp_harness_test_validate_only = false;
if ($wp_harness_test_direct) {
	if ('cli' !== PHP_SAPI || $wp_harness_test_phpunit || 2 !== count($wp_harness_test_argv) || !isset($wp_harness_test_argv[1]) || '--validate-only' !== $wp_harness_test_argv[1]) {
		wp_harness_test_diagnostic('Usage: php -n tests/bootstrap.php --validate-only (direct CLI invocation only).');
		exit(1);
	}
	$wp_harness_test_validate_only = true;
}

/* Legacy environment validation mode is deliberately ignored and removed. */
putenv('WP_HARNESS_VALIDATE_ONLY');
unset($_ENV['WP_HARNESS_VALIDATE_ONLY'], $_SERVER['WP_HARNESS_VALIDATE_ONLY']);

foreach (array('WP_TESTS_CONFIG_FILE_PATH', 'WP_TESTS_PHPUNIT_POLYFILLS_PATH') as $wp_harness_test_constant) {
	if (defined($wp_harness_test_constant)) {
		wp_harness_test_diagnostic("$wp_harness_test_constant is refused; the consumer must be WP_TESTS_DIR/wp-tests-config.php.");
		exit(1);
	}
}

$wp_harness_test_expected = getenv('WP_HARNESS_EXPECTED_VERSION');
if (false !== $wp_harness_test_expected && '' === $wp_harness_test_expected) {
	wp_harness_test_diagnostic('WP_HARNESS_EXPECTED_VERSION must not be empty when set.');
	exit(1);
}

try {
	$wp_harness_test_validated = wp_harness_test_validate_pair(
		dirname(__DIR__),
		false === $wp_harness_test_expected ? null : $wp_harness_test_expected
	);
} catch (Wp_Harness_Test_Prerelease_Refused $wp_harness_test_exception) {
	wp_harness_test_diagnostic(wp_harness_test_prerelease_refusal_message());
	exit(1);
} catch (Throwable $wp_harness_test_exception) {
	wp_harness_test_diagnostic('Test-cache validation failed: ' . $wp_harness_test_exception->getMessage());
	exit(1);
}

if ($wp_harness_test_validate_only) {
	echo 'Test cache VALID: core/tests ' . $wp_harness_test_validated[0] . '; site ' . $wp_harness_test_validated[1] . ".\n";
	exit(0);
}

$wp_harness_project_root = dirname(__DIR__);
require_once $wp_harness_project_root . '/vendor/autoload.php';
require_once $wp_harness_project_root . '/vendor/yoast/phpunit-polyfills/phpunitpolyfills-autoload.php';

$wp_harness_wp_tests_dir = $wp_harness_test_validated[4];
require_once $wp_harness_wp_tests_dir . '/includes/functions.php';

/*
 * Project-owned product loader (seed). Refused when absent or a link: an
 * integration suite that runs without the product under test is a false
 * green, so the loader file must exist and be a regular file. The seed ships
 * with the harness; the project edits it to load its own product.
 */
$wp_harness_project_loader = __DIR__ . '/bootstrap-project.php';
if (!is_file($wp_harness_project_loader) || is_link($wp_harness_project_loader)) {
	wp_harness_test_diagnostic('tests/bootstrap-project.php (project-owned seed) is missing or not regular; integration tests must load the product under test.');
	exit(1);
}
require $wp_harness_project_loader;

require $wp_harness_wp_tests_dir . '/includes/bootstrap.php';
