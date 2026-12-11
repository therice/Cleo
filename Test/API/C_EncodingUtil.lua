-- Implements the raw DEFLATE and standard Base64 operations used by audit storage.
C_EncodingUtil = {}

local deflateLevels = {
    [Enum.CompressionLevel.Default] = 6,
    [Enum.CompressionLevel.OptimizeForSpeed] = 1,
    [Enum.CompressionLevel.OptimizeForSize] = 9,
}

function C_EncodingUtil.CompressString(source, method, level)
    assert(method == nil or method == Enum.CompressionMethod.Deflate, 'Only raw DEFLATE is supported')
    local deflateLevel = assert(deflateLevels[level or Enum.CompressionLevel.Default], 'Unknown compression level')
    return (LibStub('LibDeflate'):CompressDeflate(source, {level = deflateLevel}))
end

function C_EncodingUtil.DecompressString(source, method)
    assert(method == nil or method == Enum.CompressionMethod.Deflate, 'Only raw DEFLATE is supported')
    return (LibStub('LibDeflate'):DecompressDeflate(source))
end

function C_EncodingUtil.EncodeBase64(source, variant)
    assert(variant == nil or variant == Enum.Base64Variant.Standard, 'Only standard Base64 is supported')
    return LibStub('LibBase64-1.0'):Encode(source)
end

function C_EncodingUtil.DecodeBase64(source, variant)
    assert(variant == nil or variant == Enum.Base64Variant.Standard, 'Only standard Base64 is supported')
    local base64 = LibStub('LibBase64-1.0')
    local ok, decoded = pcall(base64.Decode, base64, source)
    if ok then return decoded end
end
