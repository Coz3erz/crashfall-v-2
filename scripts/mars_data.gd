# Gameplay constants for the planet (solar output scaling etc).
class_name MarsData
extends RefCounted

const SOL_SECONDS: float = 88775.244
const SOLAR_IRRADIANCE_W_M2: float = 586.2
const EARTH_IRRADIANCE_W_M2: float = 1361.0
const GRAVITY_M_S2: float = 3.71
const PRESSURE_KPA: float = 0.636
const AXIAL_TILT_DEG: float = 25.19
const SOLAR_EFFICIENCY_VS_EARTH: float = SOLAR_IRRADIANCE_W_M2 / EARTH_IRRADIANCE_W_M2
