CREATE TABLE IF NOT EXISTS drivers (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    team TEXT NOT NULL,
    color_hex TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS tracks (
    id TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    country TEXT NOT NULL,
    length_m INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS laps (
    id UUID PRIMARY KEY,
    driver_id TEXT NOT NULL REFERENCES drivers(id),
    track_id TEXT NOT NULL REFERENCES tracks(id),
    lap_ms BIGINT NOT NULL CHECK (lap_ms > 40000),
    recorded_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_laps_track_received_at
    ON laps (track_id, received_at DESC);

CREATE INDEX IF NOT EXISTS idx_laps_track_driver
    ON laps (track_id, driver_id);

-- Catálogo fijo compartido entre backend y app móvil (12 pilotos y 3 circuitos ficticios)
INSERT INTO drivers (id, name, team, color_hex) VALUES
    ('drv-01', 'Mateo Solís',     'Scuderia Valiente', '#D32F2F'),
    ('drv-02', 'Lucía Navarro',   'Scuderia Valiente', '#D32F2F'),
    ('drv-03', 'Kenji Takahashi', 'Apex Pacífico',     '#1565C0'),
    ('drv-04', 'Elena Novak',     'Apex Pacífico',     '#1565C0'),
    ('drv-05', 'Liam Gallagher',  'Vortex Racing',     '#00838F'),
    ('drv-06', 'Sofía Mendoza',   'Vortex Racing',     '#00838F'),
    ('drv-07', 'Niels Lindholm',  'Nordic Aero',       '#2E7D32'),
    ('drv-08', 'Camila Rojas',    'Nordic Aero',       '#2E7D32'),
    ('drv-09', 'Tomasz Kowalski', 'Solstice GP',       '#EF6C00'),
    ('drv-10', 'Amina Haddad',    'Solstice GP',       '#EF6C00'),
    ('drv-11', 'Diego Paredes',   'Cinder Motorsport', '#6A1B9A'),
    ('drv-12', 'Clara Beaumont',  'Cinder Motorsport', '#6A1B9A')
ON CONFLICT (id) DO NOTHING;

INSERT INTO tracks (id, name, country, length_m) VALUES
    ('trk-costa',  'Circuito de la Costa',  'Costa Dorada', 5420),
    ('trk-andes',  'Autódromo de los Andes','Valle Alto',   4890),
    ('trk-puerto', 'Trazado del Puerto',    'Bahía Norte',  5180)
ON CONFLICT (id) DO NOTHING;
