# MT-arduino-app-cli-scripts

Setup and build scripts leveraging SSH and Arduino App CLI for uploading and running Python and C++ code on Arduino-Linux platforms without requiring an IDE. Scripts are available for various operating systems (including Windows and Linux).

## Project setup

Your Arduino source code must be contained in folders in your projects root directory; a folder called `python` for the Python code and a folder called `sketch` for the C++ code. The `python` folder should contain the main Arduino Python file `main.py`, and the `sketch` folder should contain the main Arduino sketch file `sketch.ino`.

The following file is also mandatory and must also be present in your projects root directory:

- arduino-boards.txt

This file is used by setup/build scripts to build/compile/upload the project for the defined board.

> [!NOTE]
> The file must only contain one board.

The required content for arduino-boards.txt is the board name which can be obtained from the trailing segment of the FQBN (Fully Qualified Board Name) for the board.

For example, if the FQBN is `arduino:zephyr:unoq` the required entry is:

``` text
unoq
```

Another example, if the FQBN is `arduino:zephyr:ventunoq` the required entry is:

``` text
ventunoq
```

The following file is optional and if present, must also be in your projects root directory:

- arduino-libs.txt

This file is used by setup/build scripts to automatically install the defined libraries.

Example content for arduino-libs.txt is shown below:

``` text
MT-arduino-rotary-encoder@1.1.1
MT-arduino-momentary-button@3.0.2
MT-arduino-stepper-driver@3.1.2
```

The following is another optional file which if present, must also be in your projects root directory:

``` text
requirements.py
```

This is the file file for defining Python dependencies.

To prevent Git from tracking the `out` and `build` folders created when setting up and building the project, you may include the following in your .gitignore:

``` text
build
out
```

The setup/build scripts can be added to your project using Git Submodules by running the following command:

``` shell
git submodule add https://github.com/Morgritech/MT-arduino-app-cli-scripts external/mt-arduino-app-cli-scripts
```

The resulting project folder structure should look like this:

``` text
Project
├─ external
│   └─ mt-arduino-app-cli-scripts
|       |─ setup-build-linux.sh
│       └─ setup-build-windows.cmd
├─ python
│   ├─ main.py
│   ├─ some_other_file.py
├─ sketch
│   ├─ sketch.ino
│   ├─ some_other_file.cpp
│   └─ some_other_file.h
├─ arduino-boards.txt
├─ arduino-libs.txt
├─ requirements.py
```

If you've cloned a project containing the scripts as a submodule, the files must be brought in by running the following command:

``` shell
git submodule update --init --recursive
```

If the scripts are updated in this repository, you can bring in the updates to your project by running the following commands:

``` shell
git submodule update --remote external/mt-arduino-app-cli-scripts
git add external/mt-arduino-app-cli-scripts
git commit -m "Update mt-arduino-app-cli-scripts submodule to new commit."
```

Anyone who performs a `git pull` on the project after the submodule has been updated as described above must run the following command:

``` shell
git submodule update --recursive
```

## Setup and build scripts

The following sections will assume that the submodule was created exactly as described above, however, you may replace `external/mt-arduino-app-cli-scripts` in the above and following commands with your desired directory. The commands described in the following sections must be executed in the projects root directory to allow directory paths to resolve correctly.

> [!NOTE]
> Running the scripts to setup your device will install win-sshpass (Windows) or sshpass (Linux) on your device and update your devices .ssh folder with new keys.
> For a successful setup, the Arduino and the device must be connected to the same Wi-Fi network. See official [Arduino documentation](https://docs.arduino.cc/software/app-lab/setup/overview/) for how to setup and connect the Arduino to Wi-Fi.

When running the scripts to setup the project, a config file for the Arduino will be created in a folder called `out`.
When running the scripts to build the project, the build artifact from the build process will be created in a folder called `build`.

> [!NOTE]
> When running the script to build or run the project, only the first board defined in arduino-boards.txt is used. When running the project, this must also be the board connected and setup, or the operation may fail.

### Windows

Open a PowerShell terminal, navigate to the project directory, and run the commands in the following sections.

**Setup a Windows device ready to build the project.**

Print help/usage instructions:

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -help
```

Setup the project:

This installs win-sshpass and generates ssh keys.

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -setup <username> <host IP address or name>
```

e.g.;

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -setup arduino 192.168.0.1
```

**Build the project.**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -build
```

Optionally add a release label (no spaces) which will be added to the build artifact:

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -build <release-label>
```

e.g.;

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -build v1.0.0-rc1
```

**Run the project.**

> [!NOTE]
> It is not required to build the project first before running the project as this step is automatically performed first. However, build artefacts are not generated when the project is run; for that, you must run the script to build the project as described in the previous section.

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -run
```

Optionally show the Python logs when running the project:

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -run --logs
```

Optionally show the Sketch logs/Serial monitor when running the project:

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -run --monitor
```

**Stop the running project.**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -stop
```

**Show the status of the project.**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -status
```

**Show the Python logs of the running project.**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -logs
```

**Show the Sketch logs/Serial monitor of the running project.**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -monitor
```

**Delete the config file (from the projects out folder) and SSH keys (from %HOMEPATH%\.ssh).**

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -clear
```

**Invoke arduino-app-cli.**

This can be useful if more functionality is required, beyond what the setup and build scripts provide. See the official [Arduino App CLI](https://docs.arduino.cc/software/app-lab/cli/cli/) website for more information.

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -cli <commands>
```

e.g.;

``` shell
external\mt-arduino-app-cli-scripts\setup-build-windows.ps1 -cli app list
```
