//! Indentation-aware GDScript-style lexer for Safe Scenario Actions.

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TokenKind {
    Indent,
    Dedent,
    Newline,
    Eof,
    Comment(String),
    AtIdent(String),
    Ident(String),
    Int(i64),
    Str(String),
    Colon,
    Comma,
    Dot,
    Arrow,
    LParen,
    RParen,
    LBracket,
    RBracket,
    LBrace,
    RBrace,
    Assign,
    PlusAssign,
    MinusAssign,
    Eq,
    Ne,
    Lt,
    Le,
    Gt,
    Ge,
    Plus,
    Minus,
    Star,
    Slash,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Token {
    pub kind: TokenKind,
    pub line: u32,
    pub column: u32,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LexError {
    pub line: u32,
    pub column: u32,
    pub message: String,
}

pub fn lex(source: &str) -> Result<Vec<Token>, Vec<LexError>> {
    let mut tokens = Vec::new();
    let mut errors = Vec::new();
    let mut indent_stack: Vec<usize> = vec![0];
    let mut bracket_depth: usize = 0;

    for (line_idx, raw_line) in source.lines().enumerate() {
        let line = (line_idx + 1) as u32;
        let line_str = raw_line.trim_end_matches('\r');
        let bytes = line_str.as_bytes();
        let leading = count_indent(bytes, line, &mut errors);
        let rest = &line_str[leading..];
        if rest.is_empty() {
            continue;
        }
        if bracket_depth == 0 {
            emit_indentation(leading, line, &mut indent_stack, &mut tokens, &mut errors);
        }
        if let Some(comment) = rest.strip_prefix('#') {
            tokens.push(Token {
                kind: TokenKind::Comment(comment.trim().to_string()),
                line,
                column: (leading + 1) as u32,
            });
            tokens.push(Token {
                kind: TokenKind::Newline,
                line,
                column: (line_str.len() + 1) as u32,
            });
            continue;
        }
        lex_line_tokens(
            line_str,
            leading,
            line,
            &mut bracket_depth,
            &mut tokens,
            &mut errors,
        );
        if bracket_depth == 0 {
            tokens.push(Token {
                kind: TokenKind::Newline,
                line,
                column: (line_str.len() + 1) as u32,
            });
        }
    }

    let final_line = source.lines().count().max(1) as u32;
    while indent_stack.len() > 1 {
        indent_stack.pop();
        tokens.push(Token {
            kind: TokenKind::Dedent,
            line: final_line,
            column: 1,
        });
    }
    tokens.push(Token {
        kind: TokenKind::Eof,
        line: final_line,
        column: 1,
    });
    if errors.is_empty() {
        Ok(tokens)
    } else {
        Err(errors)
    }
}

fn count_indent(bytes: &[u8], line: u32, errors: &mut Vec<LexError>) -> usize {
    let mut pos = 0;
    while pos < bytes.len() {
        match bytes[pos] {
            b' ' => pos += 1,
            b'\t' => {
                errors.push(LexError {
                    line,
                    column: (pos + 1) as u32,
                    message: "Use spaces rather than tabs for indentation.".into(),
                });
                pos += 1;
            }
            _ => break,
        }
    }
    pos
}

fn emit_indentation(
    indent: usize,
    line: u32,
    stack: &mut Vec<usize>,
    tokens: &mut Vec<Token>,
    errors: &mut Vec<LexError>,
) {
    let current = *stack.last().unwrap_or(&0);
    if indent > current {
        stack.push(indent);
        tokens.push(Token {
            kind: TokenKind::Indent,
            line,
            column: 1,
        });
    } else if indent < current {
        while stack.len() > 1 && *stack.last().unwrap_or(&0) > indent {
            stack.pop();
            tokens.push(Token {
                kind: TokenKind::Dedent,
                line,
                column: 1,
            });
        }
        if *stack.last().unwrap_or(&0) != indent {
            errors.push(LexError {
                line,
                column: (indent + 1) as u32,
                message: "Inconsistent indentation level.".into(),
            });
        }
    }
}

fn lex_line_tokens(
    line_str: &str,
    start: usize,
    line: u32,
    bracket_depth: &mut usize,
    tokens: &mut Vec<Token>,
    errors: &mut Vec<LexError>,
) {
    let bytes = line_str.as_bytes();
    let mut pos = start;
    while pos < bytes.len() {
        let ch = bytes[pos];
        if ch == b' ' || ch == b'\t' {
            pos += 1;
            continue;
        }
        if ch == b'#' {
            break;
        }
        let column = (pos + 1) as u32;
        if ch == b'"' {
            pos = lex_string(line_str, pos, line, tokens, errors);
            continue;
        }
        if ch == b'@' {
            pos = lex_annotation(line_str, pos, line, tokens, errors);
            continue;
        }
        if ch.is_ascii_digit() {
            pos = lex_int(line_str, pos, line, tokens, errors);
            continue;
        }
        if ch.is_ascii_alphabetic() || ch == b'_' {
            pos = lex_ident(line_str, pos, line, tokens);
            continue;
        }
        if let Some((kind, advance)) = lex_punct(bytes, pos) {
            match kind {
                TokenKind::LParen | TokenKind::LBracket | TokenKind::LBrace => *bracket_depth += 1,
                TokenKind::RParen | TokenKind::RBracket | TokenKind::RBrace => {
                    *bracket_depth = bracket_depth.saturating_sub(1);
                }
                _ => {}
            }
            tokens.push(Token { kind, line, column });
            pos += advance;
            continue;
        }
        errors.push(LexError {
            line,
            column,
            message: format!(
                "Unexpected character '{}'.",
                line_str[pos..].chars().next().unwrap_or('?')
            ),
        });
        pos += 1;
    }
}

fn lex_string(
    line_str: &str,
    start: usize,
    line: u32,
    tokens: &mut Vec<Token>,
    errors: &mut Vec<LexError>,
) -> usize {
    let mut out = String::new();
    let mut chars = line_str[start + 1..].char_indices().peekable();
    while let Some((offset, ch)) = chars.next() {
        if ch == '"' {
            tokens.push(Token {
                kind: TokenKind::Str(out),
                line,
                column: (start + 1) as u32,
            });
            return start + 1 + offset + 1;
        }
        if ch == '\\' {
            if let Some((_, escaped)) = chars.next() {
                match escaped {
                    'n' => out.push('\n'),
                    't' => out.push('\t'),
                    '"' => out.push('"'),
                    '\\' => out.push('\\'),
                    other => out.push(other),
                }
                continue;
            }
            break;
        }
        out.push(ch);
    }
    errors.push(LexError {
        line,
        column: (start + 1) as u32,
        message: "Unterminated string literal.".into(),
    });
    line_str.len()
}

fn lex_annotation(
    line_str: &str,
    start: usize,
    line: u32,
    tokens: &mut Vec<Token>,
    errors: &mut Vec<LexError>,
) -> usize {
    let bytes = line_str.as_bytes();
    let mut end = start + 1;
    while end < bytes.len() && (bytes[end].is_ascii_alphanumeric() || bytes[end] == b'_') {
        end += 1;
    }
    if end == start + 1 {
        errors.push(LexError {
            line,
            column: (start + 1) as u32,
            message: "Expected annotation name after '@'.".into(),
        });
        return end;
    }
    tokens.push(Token {
        kind: TokenKind::AtIdent(line_str[start + 1..end].to_string()),
        line,
        column: (start + 1) as u32,
    });
    end
}

fn lex_int(
    line_str: &str,
    start: usize,
    line: u32,
    tokens: &mut Vec<Token>,
    errors: &mut Vec<LexError>,
) -> usize {
    let bytes = line_str.as_bytes();
    let mut end = start;
    while end < bytes.len() && bytes[end].is_ascii_digit() {
        end += 1;
    }
    match line_str[start..end].parse::<i64>() {
        Ok(value) => tokens.push(Token {
            kind: TokenKind::Int(value),
            line,
            column: (start + 1) as u32,
        }),
        Err(_) => errors.push(LexError {
            line,
            column: (start + 1) as u32,
            message: "Integer literal is out of 64-bit signed range.".into(),
        }),
    }
    end
}

fn lex_ident(line_str: &str, start: usize, line: u32, tokens: &mut Vec<Token>) -> usize {
    let bytes = line_str.as_bytes();
    let mut end = start;
    while end < bytes.len() && (bytes[end].is_ascii_alphanumeric() || bytes[end] == b'_') {
        end += 1;
    }
    tokens.push(Token {
        kind: TokenKind::Ident(line_str[start..end].to_string()),
        line,
        column: (start + 1) as u32,
    });
    end
}

fn lex_punct(bytes: &[u8], pos: usize) -> Option<(TokenKind, usize)> {
    let next = bytes.get(pos + 1).copied();
    match (bytes[pos], next) {
        (b'-', Some(b'>')) => Some((TokenKind::Arrow, 2)),
        (b'+', Some(b'=')) => Some((TokenKind::PlusAssign, 2)),
        (b'-', Some(b'=')) => Some((TokenKind::MinusAssign, 2)),
        (b'=', Some(b'=')) => Some((TokenKind::Eq, 2)),
        (b'!', Some(b'=')) => Some((TokenKind::Ne, 2)),
        (b'<', Some(b'=')) => Some((TokenKind::Le, 2)),
        (b'>', Some(b'=')) => Some((TokenKind::Ge, 2)),
        (b':', _) => Some((TokenKind::Colon, 1)),
        (b',', _) => Some((TokenKind::Comma, 1)),
        (b'.', _) => Some((TokenKind::Dot, 1)),
        (b'(', _) => Some((TokenKind::LParen, 1)),
        (b')', _) => Some((TokenKind::RParen, 1)),
        (b'[', _) => Some((TokenKind::LBracket, 1)),
        (b']', _) => Some((TokenKind::RBracket, 1)),
        (b'{', _) => Some((TokenKind::LBrace, 1)),
        (b'}', _) => Some((TokenKind::RBrace, 1)),
        (b'=', _) => Some((TokenKind::Assign, 1)),
        (b'<', _) => Some((TokenKind::Lt, 1)),
        (b'>', _) => Some((TokenKind::Gt, 1)),
        (b'+', _) => Some((TokenKind::Plus, 1)),
        (b'-', _) => Some((TokenKind::Minus, 1)),
        (b'*', _) => Some((TokenKind::Star, 1)),
        (b'/', _) => Some((TokenKind::Slash, 1)),
        _ => None,
    }
}
