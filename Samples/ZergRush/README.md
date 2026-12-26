# Zerg Rush · Литейная

Zerg Rush is a single-player rhythm shooter for Windows x64. Two original 150 BPM tracks drive a four-wave fight and an endless night mode. The game uses AdaEngine Core3D, SAGA Vulkan and XAudio2. Menus and in-game instructions are in Russian.

![The Conductor standing beside the furnace on the title screen](Design/FurnaceKnight.png)

The four opponents use [15 skeletal animations](Design/Credits.md) with attacks timed to the music. The [Blender scene](Tools/IronChoir.blend) contains the rigs and both weapons. The game loads the GLB files directly. Core3D renders the arena with selectable motion blur before the game draws the reticle and beat markers.

## Build the sample

Open PowerShell 7 here with Git, Swift 6.3.1 and Visual Studio 2022 C++ tools installed. For a first build, allow Git and SwiftPM to download the pinned dependencies.

```powershell
pwsh -NoProfile -File Tools/Package.ps1 -Boost -Build
& '.\Zerg Rush.exe'
```

The script fetches the Ada revision in `Package.swift` into the project cache. SwiftPM needs that checkout to load Ada's nested packages. For engine development, set `ADAENGINE_PACKAGE_PATH` to an absolute path to the Ada source tree. Use the build script from the sample root. The Swift app builds its scene at runtime.

The accelerated build applies [a Vulkan queue patch](Tools/SAGA-Vulkan.patch) to an isolated copy of the pinned SAGA dependency. To use the original dependency, omit `-Boost`. To package a portable build, add `-Zip`. [The validation guide](Design/Validation.md) describes the two build paths, test controls and measurements.

Press Enter on «В бой» to start. Move with WASD, turn with the mouse, fire with the left button or E and tap in time with the yellow marks. Space jumps twice. Shift dashes, Q swaps weapons, R reloads and Esc pauses. F toggles fullscreen. In «Настройки», «Размытие в движении» controls motion blur.

## Инструкция на русском

Одиночный ритм-шутер для Windows x64 на AdaEngine. Четыре волны, два ствола и одна раскалённая литейная. Останови Дирижёра или поставь рекорд в ночном «Выживании».

## Первый бой

1. Распакуй архив целиком. Оставь папку `Play` рядом с `Zerg Rush.exe`. Если уже открыт проект, можешь сразу запустить `Zerg Rush.exe`.
2. Нажми Enter на «В бой». При первом запуске выбрана сложность «Легко».
3. Наведи точку на демона. Когда жёлтые метки сойдутся у прицела, нажми левую кнопку мыши. Можно зажать её для очереди. Отпусти и нажми снова на следующем ударе барабана.
4. Двигайся вбок, когда демон поднимает руки. Прыгай на голубые площадки, чтобы взлететь над толпой. Зелёный крест возвращает здоровье, жёлтые патроны пополняют запас.

В меню строка «Трек» даёт послушать восемь секунд выбранной музыки. «Литьё» и «Напор» играют в темпе 150 ударов в минуту. Обе композиции доступны в каждом режиме.

Гончая бьёт вблизи. Провидец парит над ареной и стреляет издалека. Когда Страж готовится к рывку, уклонись в сторону. В последней волне Дирижёр чередует удары и залпы.

## Управление

| Действие | Клавиши |
| --- | --- |
| Бег | W A S D |
| Прицел | Мышь или стрелки |
| Один выстрел или очередь | Левая кнопка мыши или E |
| Сменить оружие | Правая кнопка мыши, колесо или Q |
| Пулемёт «Мельница» | 1 |
| Дробовик «Разлом» | 2 |
| Перезарядка | R |
| Прыжок, второй прыжок в воздухе | Пробел |
| Рывок по направлению движения | Shift |
| Пауза или возврат | Esc |
| Полный экран или окно | F |
| Выбрать строку меню | Tab, Shift + Tab, W и S, стрелки вверх и вниз |
| Изменить параметр | A и D, стрелки влево и вправо или щелчок по указателю |
| Подтвердить | Enter, пробел или левая кнопка мыши |

## Как набрать очки

* Попадание «В такт» удваивает урон, «Точно» увеличивает его вчетверо. Бонус действует в начале очереди. Без ритма оружие продолжает стрелять.
* Добивай в такт, чтобы вернуть здоровье. Каждые четыре удачных попадания в серии поднимают множитель очков вплоть до ×5. Урон от демона сбрасывает серию.
* «В такт» на экране результата показывает долю своевременных нажатий. Ранг S требует хотя бы восьми ритмичных нажатий и точности ритма от 90%.
* На ближней дистанции «Разлом» поражает сразу нескольких врагов. Уходи с линии атаки рывком. Тонкая голубая полоска под здоровьем показывает его готовность.
* Чтобы победить в «Литейной», одолей 49 противников, включая Дирижёра. В «Выживании» новые отряды приходят с флангов всё чаще. У каждого режима свой рекорд.

## Звук и изображение

Если метки расходятся с тем, что слышишь, открой «Настройки», выбери «Калибровка» и восемь раз нажми пробел в такт щелчкам. Громкость эффектов должна быть выше нуля. Поправку также можно задать вручную с шагом 5 мс. При смене колонок или наушников проверь её снова.

«Графика» по умолчанию стоит на «Детали». Если игра замедляется, выбери «Быстро». Движок отрисует сцену в 75% разрешения по каждой оси и восстановит полную картинку по нескольким кадрам. Интерфейс всегда остаётся в полном разрешении.

В «Настройках» найди «Размытие в движении». Стрелками выбери «Выкл.», «Лёгкое» или «Сильное». Эффект виден в бою при резких поворотах. Прицел, метки ритма и цифры остаются чёткими. По умолчанию стоит лёгкое размытие. Если в Windows отключены анимации или в старом профиле выключена тряска, размытие сначала отключено. Можно поменять его отдельно от тряски.

Здесь же можно поменять угол обзора, чувствительность мыши и включить счётчик кадров. Счётчик показывает, сколько кадров игра передала движку за секунду. Монитор может показывать их реже.

В игре есть яркие вспышки выстрелов, быстрые повороты и фантастические демоны. Тряску можно отключить ещё до первого боя. Игра автоматически встаёт на паузу при потере фокуса.

## Если запуск не удался

Нужны Windows x64, драйвер видеокарты с поддержкой Vulkan и звуковое устройство для музыки. Для готовой сборки не требуются Blender, редактор AdaEngine или интернет. Если звук недоступен, метки ритма работают по внутреннему таймеру. После подключения устройства перезапусти игру.

Журнал последнего запуска находится в `%LOCALAPPDATA%\ZergRush\latest.log`. Настройки и рекорды записываются в `%LOCALAPPDATA%\ZergRush\settings.json`. При повреждении файла игра откроется с исходными настройками. Чтобы выйти из боя с сохранением рекорда, сначала нажми Esc.

Если на конкретном драйвере появляются артефакты, закрой игру и попробуй запустить `& '.\Zerg Rush.exe' --serial` из PowerShell в распакованной папке. Это отключает параллельную обработку команд Vulkan только на этот запуск. Частота кадров может снизиться.

Сведения о материалах, шрифтах и библиотеках находятся в `Play\Notices\Credits.md`. Инструкции для разработчика в исходном проекте лежат в `Design\Validation.md`.
