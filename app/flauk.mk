# NPU=1 builds with Qualcomm's QNN runtime: the mpe_npu_qualcomm module and the NPU switch in the app.
NPU ?= 0
$(this).build_flags = --android-project-arg=npu=$(NPU) --dart-define=NPU=$(NPU)
$(this).prebuild = [ -d ../packages/audio_io/third_party/litert ] $(if $(filter 0,$(NPU)),,&& [ -d ../packages/audio_io/third_party/litert-qnn ]) \
	|| ../packages/audio_io/tool/fetch_litert.sh $(if $(filter 0,$(NPU)),,--qnn)
