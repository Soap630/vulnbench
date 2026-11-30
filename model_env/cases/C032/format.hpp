inline void set_bytes(const std::string& key, Bytes& input) {
    FFAMediaFormatJni format{};
    for (auto& entry : jni_amediaformat_mapping) {
        if (!entry.owner) break;
        auto* address = reinterpret_cast<unsigned char*>(&format.jfields) + entry.offset;
        const FFJniField* id = &entry;
        std::memcpy(address, &id, sizeof(id));
    }
    mediaformat_jni_setBuffer(&format.api, key.c_str(), input.data(), input.size());
}
