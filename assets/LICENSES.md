# Where the assets come from

Everything not listed here (ship, astronaut, buildings, relics, plants, sound effects, music, clouds near the ground,
frost, icons of the app itself) was made for this game by the scripts in [`tools/`](../tools).

The same credits, with the full licence texts, are in the game under Credits.

## Maps of real worlds

Changed for the game: turned into cube maps, colours balanced, gaps filled, heights packed.

| Used for | Source | Terms |
|---|---|---|
| Earth, colour | [Blue Marble Next Generation](https://science.nasa.gov/earth/earth-observatory/), August. NASA Earth Observatory | Public domain (NASA) |
| Earth, height | [ETOPO 2022](https://www.ncei.noaa.gov/products/etopo-global-relief-model), 60 arc-seconds. NOAA National Centers for Environmental Information | Public domain (NOAA) |
| Moon, colour and height | [CGI Moon Kit](https://svs.gsfc.nasa.gov/4720), from LRO's LROC and LOLA. NASA Scientific Visualization Studio | Public domain (NASA) |
| Mars, colour | [Viking colour mosaic, 925 m](https://astrogeology.usgs.gov/search/map/mars_viking_colorized_global_mosaic_925m). USGS Astrogeology | Public domain (USGS) |
| Mars, height | [MOLA MEGDR](https://pds-geosciences.wustl.edu/missions/mgs/megdr.html). NASA Planetary Data System | Public domain (NASA) |
| Io, Europa, Ganymede, Callisto | Galileo and Voyager mosaics. [USGS Astrogeology](https://astrogeology.usgs.gov/search) | Public domain (USGS) |
| Titan, Enceladus | Cassini ISS mosaics. USGS Astrogeology | Public domain (USGS) |
| Triton | Voyager 2 mosaic. USGS Astrogeology | Public domain (USGS) |
| Mercury, height | [MESSENGER elevation model, 665 m](https://planetarymaps.usgs.gov/mosaic/Mercury_Messenger_USGS_DEM_Global_665m_v2.tif). USGS Astrogeology | Public domain (USGS) |
| Venus, ground and height | [Magellan radar mosaic](https://planetarymaps.usgs.gov/mosaic/Venus_Magellan_C3-MDIR_Global_Mosaic_2025m.tif) and [topography](https://planetarymaps.usgs.gov/mosaic/Venus_Magellan_Topography_Global_4641m_v02.tif). USGS Astrogeology | Public domain (USGS) |
| Pluto, Charon | [New Horizons mosaics and elevation model, 300 m](https://astrogeology.usgs.gov/search/map/pluto_new_horizons_lorri_mvic_global_dem_300m). USGS Astrogeology | Public domain (USGS) |
| Mercury, colour, the cloud tops of Venus, Jupiter, Saturn and its rings, Uranus, Neptune, Earth's clouds and city lights | [Solar System Scope](https://www.solarsystemscope.com/textures/) | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Milky Way | [Deep Star Maps 2020](https://svs.gsfc.nasa.gov/4851). NASA Goddard Space Flight Center Scientific Visualization Studio. Gaia DR2: ESA, Gaia, DPAC | Public domain (NASA), credit asked |
| Bright stars | [Yale Bright Star Catalogue](http://tdc-www.harvard.edu/catalogs/bsc5.html), 5th revised edition, Hoffleit and Warren | Free to use, credit asked |
| Positions of the planets | [Keplerian elements](https://ssd.jpl.nasa.gov/planets/approx_pos.html), E. M. Standish, NASA Jet Propulsion Laboratory | Public domain (NASA) |

Exact addresses: [`tools/pipeline/sources.txt`](../tools/pipeline/sources.txt).

Heights of Io, Europa, Ganymede, Callisto, Titan, Enceladus and Triton are modelled from the pictures, because no global
elevation map of them exists. The clouds of the giants that one can fly through, and those under the ceiling of Venus, are
made up.

## Ground and rocks

Photo scans from [Poly Haven](https://polyhaven.com), all CC0. Changed: resampled, packed, reduced to phone size.

* Ground: [moon_02](https://polyhaven.com/a/moon_02), [moon_dusted_05](https://polyhaven.com/a/moon_dusted_05),
  [gravelly_sand](https://polyhaven.com/a/gravelly_sand), [red_laterite_soil_stones](https://polyhaven.com/a/red_laterite_soil_stones),
  [red_sand](https://polyhaven.com/a/red_sand), [cliff_side](https://polyhaven.com/a/cliff_side),
  [rock_face_03](https://polyhaven.com/a/rock_face_03), [rock_boulder_dry](https://polyhaven.com/a/rock_boulder_dry),
  [leafy_grass](https://polyhaven.com/a/leafy_grass), [rock_ground_02](https://polyhaven.com/a/rock_ground_02),
  [dry_ground_01](https://polyhaven.com/a/dry_ground_01)
* Rocks: [moon_rock_01](https://polyhaven.com/a/moon_rock_01), [moon_rock_02](https://polyhaven.com/a/moon_rock_02),
  [moon_rock_05](https://polyhaven.com/a/moon_rock_05), [moon_rock_07](https://polyhaven.com/a/moon_rock_07),
  [boulder_01](https://polyhaven.com/a/boulder_01), [namaqualand_boulder_04](https://polyhaven.com/a/namaqualand_boulder_04),
  [namaqualand_boulder_05](https://polyhaven.com/a/namaqualand_boulder_05), [rock_07](https://polyhaven.com/a/rock_07)

## Type and icons

| | Licence |
|---|---|
| [Figtree](https://github.com/erikdkennedy/figtree), The Figtree Project Authors. Latin letters only | [OFL 1.1](ui/fonts/OFL-Figtree.txt) |
| [Tabler Icons](https://tabler.io/icons), Paweł Kuna | [MIT](ui/icons/LICENSE.txt) |

## Engine

[Godot Engine](https://godotengine.org), MIT, and the libraries inside it. The game shows all their texts itself.
