#!/bin/sh
set -eu

source="$SRCROOT/WordDataSources"
data="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/WordData"
mkdir -p "$data"

extract_data() {
    name="$1"
    variable="$2"
    printf '\n%s\n\n' "$name"
    if ! awk -v prefix="window.$variable = " -v output="$data/$name.json" '
        index($0, prefix) == 1 {
            payload = substr($0, length(prefix) + 1)
            if (substr(payload, length(payload)) != ";") exit 1
            print substr(payload, 1, length(payload) - 1) > output
            records++
            next
        }
        { print }
        END { if (records != 1) exit 1 }
    ' "$source/$name.js"; then
        printf 'error: Could not extract Wordnet data from %s.js.\n' "$name" >&2
        exit 1
    fi
}

# Keep the build data in its original ID order and include the source license notices.
{
    printf '%s\n' 'Wordnet data attribution' \
        'BNC/COCA word lists: https://www.wgtn.ac.nz/lals/resources/paul-nations-resources/vocabulary-lists' \
        'LLM World of Words: https://github.com/LLMWorldOfWords/LWOW' \
        'Linguabase: https://www.linguabase.org/' \
        '离线朗读：Kokoro-82M v1.0 · af_heart · https://huggingface.co/hexgrad/Kokoro-82M' \
        '推理运行时：Microsoft ONNX Runtime · https://onnxruntime.ai/'
    extract_data graph wordnetData
    extract_data pos-graph wordnetPosData
    extract_data lexicon wordnetLexicon
    extract_data pos-glosses wordnetPosGlosses
    extract_data details-data wordnetDetails
    extract_data family-details wordnetFamilyDetails
} > "$data/Credits.txt"
