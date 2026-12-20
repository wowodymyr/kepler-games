/* Minimal NVAPI stub for games that spin when nvapi.dll is missing (e.g. GTA IV 1.0.8.0 under Wine).
   NvAPI_Initialize/Unload succeed, display/GPU enumeration ends immediately,
   everything else reports NVAPI_NO_IMPLEMENTATION. */
#define NVAPI_OK 0
#define NVAPI_NO_IMPLEMENTATION (-3)
#define NVAPI_NVIDIA_DEVICE_NOT_FOUND (-6)
#define NVAPI_END_ENUMERATION (-7)
static int __cdecl ok(void) { return NVAPI_OK; }
static int __cdecl end_enum(void) { return NVAPI_END_ENUMERATION; }
static int __cdecl no_gpu(void) { return NVAPI_NVIDIA_DEVICE_NOT_FOUND; }
static int __cdecl unimplemented(void) { return NVAPI_NO_IMPLEMENTATION; }
__declspec(dllexport) void* __cdecl nvapi_QueryInterface(unsigned int id) {
    switch (id) {
    case 0x0150E828: /* NvAPI_Initialize */
    case 0xD22BDD7E: /* NvAPI_Unload */
        return (void*)ok;
    case 0x9ABDD40D: /* NvAPI_EnumNvidiaDisplayHandle */
    case 0x20DE9260: /* NvAPI_EnumNvidiaUnAttachedDisplayHandle */
        return (void*)end_enum;
    case 0xE5AC921F: /* NvAPI_EnumPhysicalGPUs */
    case 0xD9930B07: /* NvAPI_EnumLogicalGPUs */
        return (void*)no_gpu;
    default:
        return (void*)unimplemented;
    }
}
