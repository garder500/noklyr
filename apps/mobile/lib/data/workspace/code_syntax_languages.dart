part of 'code_syntax.dart';

enum _SyntaxLanguage {
  json,
  yaml,
  toml,
  markdown,
  html,
  css,
  js,
  dart,
  rust,
  python,
  shell,
  plain,
}

_SyntaxLanguage _languageOf(String path, String content) {
  final name = path.split('/').last.toLowerCase();
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 && dot < name.length - 1 ? name.substring(dot + 1) : '';
  switch (ext) {
    case 'json':
    case 'jsonc':
    case 'geojson':
      return _SyntaxLanguage.json;
    case 'yaml':
    case 'yml':
      return _SyntaxLanguage.yaml;
    case 'toml':
      return _SyntaxLanguage.toml;
    case 'md':
    case 'markdown':
    case 'mdx':
      return _SyntaxLanguage.markdown;
    case 'html':
    case 'htm':
    case 'xhtml':
    case 'svg':
      return _SyntaxLanguage.html;
    case 'css':
      return _SyntaxLanguage.css;
    case 'js':
    case 'mjs':
    case 'cjs':
    case 'jsx':
    case 'ts':
    case 'tsx':
      return _SyntaxLanguage.js;
    case 'dart':
      return _SyntaxLanguage.dart;
    case 'rs':
      return _SyntaxLanguage.rust;
    case 'py':
    case 'pyi':
      return _SyntaxLanguage.python;
    case 'sh':
    case 'bash':
    case 'zsh':
    case 'ksh':
    case 'fish':
      return _SyntaxLanguage.shell;
  }
  return switch (detectLanguage(path, content)) {
    CodeLanguage.json => _SyntaxLanguage.json,
    CodeLanguage.yaml => _SyntaxLanguage.yaml,
    CodeLanguage.toml => _SyntaxLanguage.toml,
    CodeLanguage.markdown => _SyntaxLanguage.markdown,
    CodeLanguage.html => _SyntaxLanguage.html,
    CodeLanguage.css => _SyntaxLanguage.css,
    CodeLanguage.js => _SyntaxLanguage.js,
    CodeLanguage.plain => _SyntaxLanguage.plain,
  };
}

final Set<String> _jsKeywords =
    '''
const let var function return if else for while do switch case break continue new
class extends super this typeof instanceof in of try catch finally throw async await
yield import export from default null true false undefined void delete static get set
interface type enum implements namespace declare readonly public private protected
abstract as satisfies keyof infer never unknown any string number boolean object
symbol bigint globalThis console'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _dartKeywords =
    '''
abstract as assert async await base break case catch class const continue covariant
default deferred do dynamic else enum export extends extension external factory
false final finally for get hide if implements import in interface is late library
mixin new null on operator part required rethrow return sealed set show static super
switch sync this throw true try typedef var void when while with yield'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _rustKeywords =
    '''
as async await break const continue crate dyn else enum extern false fn for if impl
in let loop match mod move mut pub ref return self Self static struct super trait
true type union unsafe use where while'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _pythonKeywords =
    '''
and as assert async await break class continue def del elif else except False finally
for from global if import in is lambda None nonlocal not or pass raise return True
try while with yield match case'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _shellKeywords =
    '''
if then else elif fi for while until do done case esac function in select time local
export readonly declare unset shift return break continue'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _cssKeywords =
    '''
media supports keyframes import charset font-face page layer container'''
        .split(RegExp(r'\s+'))
        .toSet();

final Set<String> _yamlLiterals = 'true false null yes no on off'
    .split(' ')
    .toSet();
final Set<String> _tomlLiterals = 'true false'.split(' ').toSet();

Set<String>? _keywordsFor(_SyntaxLanguage language) => switch (language) {
  _SyntaxLanguage.js => _jsKeywords,
  _SyntaxLanguage.dart => _dartKeywords,
  _SyntaxLanguage.rust => _rustKeywords,
  _SyntaxLanguage.python => _pythonKeywords,
  _SyntaxLanguage.shell => _shellKeywords,
  _SyntaxLanguage.css => _cssKeywords,
  _SyntaxLanguage.yaml => _yamlLiterals,
  _SyntaxLanguage.toml => _tomlLiterals,
  _ => null,
};
