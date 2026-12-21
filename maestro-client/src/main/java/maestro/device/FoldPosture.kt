package maestro.device

/**
 * Hinge postures of a foldable phone (iPhone Duo), as the hinge angle in degrees:
 * 0 is folded shut (cover display), 180 is flat (inner display).
 */
enum class FoldPosture(val degrees: Double, val aliases: List<String>) {
    FLAT(180.0, listOf("open")),
    CLOSED(0.0, listOf("folded")),
    HALF_FOLD(90.0, listOf("laptop"));

    companion object {
        // Ignores case and underscores, like DeviceOrientation.getByName: "half_fold",
        // "halfFold" and "HALF_FOLD" all match HALF_FOLD.
        fun getByName(name: String): FoldPosture? {
            val wanted = comparableName(name)
            return entries.find { posture ->
                comparableName(posture.name) == wanted || posture.aliases.any { comparableName(it) == wanted }
            }
        }

        private fun comparableName(name: String): String = name.lowercase().replace("_", "")
    }
}
