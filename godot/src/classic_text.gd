extends RefCounted

## Local mirror of the core's Classic character set (providence-core
## codecs/classic_text_resources.rs MAC_ROMAN_HIGH) so a form can mark a character Classic can't
## show while the author types. The core encoder stays the authority at Apply; each character
## Classic can show is stored in exactly one byte, so a character count is also the stored length.
const HIGH := "ÄÅÇÉÑÖÜáàâäãåçéèêëíìîïñóòôöõúùûü†°¢£§•¶ß®©™´¨≠ÆØ∞±≤≥¥µ∂∑∏π∫ªºΩæø¿¡¬√ƒ≈∆«»…\u00a0ÀÃÕŒœ–—“”‘’÷◊ÿŸ⁄€‹›ﬁﬂ‡·‚„‰ÂÊÁËÈÍÎÏÌÓÔ\uf8ffÒÚÛÙıˆ˜¯˘˙˚¸˝˛ˇ"


static func can_show(character: String) -> bool:
	var code := character.unicode_at(0)
	return (code > 0 and code < 128) or HIGH.contains(character)


## The first character Classic can't show, or "" when the whole text can be stored.
static func first_unshowable(text: String) -> String:
	for index in text.length():
		if not can_show(text[index]): return text[index]
	return ""
