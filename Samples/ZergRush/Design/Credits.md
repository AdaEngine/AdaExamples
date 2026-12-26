# Материалы и инструменты

Геометрия литейной создана на Swift. Модели оружия сделаны в Blender. Сценарий Tools/sculpt.py собирает сцену Tools/IronChoir.blend, экспортирует два ствола и импортирует четырёх анимированных противников.

Для персонажей использованы предоставленные автором игры модели с исходными текстурами. Скелеты и 15 анимаций подготовлены в Blender. AdaEngine загружает их непосредственно из GLB.

| Персонаж | Файл | Кости | Анимации |
| --- | --- | ---: | --- |
| Гончая | HornedStalker.glb | 27 | Idle, Walk, Run, Attack |
| Провидец | HoodedReaper.glb | 26 | Hover, Glide, Cast |
| Страж | RamJuggernaut.glb | 23 | Idle, Walk, Attack, Charge |
| Дирижёр | FurnaceKnight.glb | 25 | Idle, Walk, Attack, Cast |

Оригинальные инструментальные композиции «Литьё» и «Напор» созданы для проекта через Sound. В игре звучат полные версии длительностью 96 и 76,8 секунды. В звуках механизмов и боя использованы собственный синтез и исходная дорожка шумов Sound. Частота дискретизации 48 кГц, стерео.

## Изображения и шрифты

Сканы материалов и небесная панорама взяты из [библиотеки Poly Haven с лицензией CC0](https://polyhaven.com/license). Игровые шейдеры меняют масштаб, цвет и освещение. Панорама подготовлена в разрешении 3072 по ширине.

* [Бетонный пол](https://polyhaven.com/a/concrete_floor_damaged_01)
* [Стены](https://polyhaven.com/a/concrete_wall_004)
* [Рифлёный металл](https://polyhaven.com/a/metal_plate)
* [Ржавчина](https://polyhaven.com/a/rusty_metal_04)
* [Скальная порода](https://polyhaven.com/a/dark_rock_02)
* [Небо](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky)

Для кириллицы и латиницы использован [Oswald](https://github.com/google/fonts/tree/main/ofl/oswald). Условия SIL Open Font License приложены в Assets/Oswald-OFL.txt.

## Исполнение

[Swift](https://www.swift.org/about/) 6.3.1 для Windows с библиотеками Foundation и Dispatch. Библиотеки берутся из установленного пакета среды выполнения. Сценарий сборки загружает исходники [AdaEngine](https://github.com/AdaEngine/Ada) в локальный кэш проекта.

Тексты уведомлений зависимостей лежат в Play/Notices. Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved. TinyXML-2 by Lee Thomason. Windows, Visual C++ и XAudio2 являются технологиями Microsoft. Для отображения используется SAGA Vulkan.

В ускоренной сборке использована SAGA из AdaEngine на ревизии `fce0d53d500106a8ab7f58b37d43cc33bba3fa31` с изменениями обработки очереди команд Vulkan. Патч `Tools/SAGA-Vulkan.patch` и сценарий сборки `Tools/Accelerate.ps1` находятся в исходном проекте.
