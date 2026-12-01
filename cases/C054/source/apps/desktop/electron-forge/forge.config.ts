import type { ForgeConfig } from "@electron-forge/shared-types";

const config: ForgeConfig = {

    plugins: [
        {
            name: "@electron-forge/plugin-auto-unpack-natives",
            config: {}
        }
    ],

};

export default config;
