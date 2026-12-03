extends RefCounted
## Caps a container's content at a width on wide screens. The content and a sibling spacer both
## expand; the spacer's stretch ratio takes whatever exceeds the cap. Ratios, unlike minimum
## sizes, never feed back into the parent's minimum, so the page can still shrink freely.
## The content keeps a stretch ratio of 1.


static func fit(spacer: Control, available: float, cap: float) -> void:
	spacer.visible = available > cap
	spacer.size_flags_stretch_ratio = maxf(0.001, (available - cap) / cap)
