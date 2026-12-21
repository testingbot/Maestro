package maestro.orchestra.yaml

import com.fasterxml.jackson.annotation.JsonCreator
import com.fasterxml.jackson.core.JsonParser
import com.fasterxml.jackson.core.TreeNode
import com.fasterxml.jackson.databind.DeserializationContext
import com.fasterxml.jackson.databind.JsonDeserializer
import com.fasterxml.jackson.databind.JsonNode
import com.fasterxml.jackson.databind.ObjectMapper
import com.fasterxml.jackson.databind.annotation.JsonDeserialize
import maestro.device.FoldPosture
import maestro.orchestra.SetFoldPostureCommand
import maestro.orchestra.yaml.schema.YamlRequiresOneOf
import maestro.orchestra.yaml.schema.YamlValues

/**
 * `setFoldPosture` for a foldable iPhone (iPhone Duo):
 *
 * ```yaml
 * - setFoldPosture: halfFold          # flat | open, closed | folded, halfFold | laptop
 * - setFoldPosture:
 *     posture: closed
 *     label: Fold the phone
 *     optional: true
 * - setFoldPosture:
 *     angle: 40                       # degrees, 0 (folded) to 180 (flat)
 * ```
 */
@YamlRequiresOneOf("posture", "angle", exclusive = true)
@JsonDeserialize(using = YamlSetFoldPostureDeserializer::class)
data class YamlSetFoldPosture(
    @YamlValues(FoldPosture::class)
    val posture: String? = null,
    val angle: Double? = null,
    val label: String? = null,
    val optional: Boolean = false,
) {
    companion object {
        @JvmStatic
        @JsonCreator(mode = JsonCreator.Mode.DELEGATING)
        fun parse(@YamlValues(FoldPosture::class) posture: String) = YamlSetFoldPosture(posture = posture)
    }
}

class YamlSetFoldPostureDeserializer : JsonDeserializer<YamlSetFoldPosture>() {
    override fun deserialize(parser: JsonParser, context: DeserializationContext): YamlSetFoldPosture {
        val mapper = (parser.codec as ObjectMapper)
        val root: TreeNode = mapper.readTree(parser)

        if (root.isValueNode) {
            val posture = (root as JsonNode).asText()
            validatePostureIfLiteral(posture)
            return YamlSetFoldPosture(posture = posture)
        }

        val node = root as JsonNode
        val posture = node.get("posture")?.asText()
        val angleNode = node.get("angle")
        if (angleNode != null && !angleNode.isNumber) {
            throw IllegalArgumentException("setFoldPosture angle must be a number of degrees from 0 (folded) to 180 (flat), got: ${angleNode.asText()}")
        }
        val angle = angleNode?.asDouble()
        if ((posture == null) == (angle == null)) {
            throw IllegalArgumentException("setFoldPosture needs exactly one of 'posture' or 'angle'")
        }
        posture?.let { validatePostureIfLiteral(it) }
        angle?.let { validateAngle(it) }

        return YamlSetFoldPosture(
            posture = posture,
            angle = angle,
            label = node.get("label")?.asText(),
            optional = node.get("optional")?.asBoolean() ?: false,
        )
    }

    private fun validatePostureIfLiteral(posture: String) {
        if (posture.contains("\${")) return
        if (FoldPosture.getByName(posture) == null) {
            throw IllegalArgumentException(SetFoldPostureCommand.unknownPosture(posture))
        }
    }

    private fun validateAngle(degrees: Double) {
        if (degrees < 0 || degrees > 180) {
            throw IllegalArgumentException("setFoldPosture angle must be a number of degrees from 0 (folded) to 180 (flat), got: $degrees")
        }
    }
}
