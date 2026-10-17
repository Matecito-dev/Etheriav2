#if UNITY_EDITOR
using System;
using System.Linq;
using UnityEditor;
using UnityEditor.PackageManager;
using UnityEditor.PackageManager.Requests;
using UnityEngine;

namespace Etheria.EditorTools
{
    /// <summary>Installs the MIT URP volumetric-fog package through Unity's Package Manager API.</summary>
    public static class EtheriaVolumetricPackageInstaller
    {
        private const string PackageName = "com.cqf.urpvolumetricfog";
        private const string PackageGitUrl = "https://github.com/CristianQiu/Unity-URP-Volumetric-Light.git#main";
        private const double TimeoutSeconds = 600d;
        private static ListRequest _listRequest;
        private static AddRequest _addRequest;
        private static double _deadline;

        [MenuItem("Etheria/Environment/Install MIT URP volumetric fog", priority = 33)]
        public static void Install()
        {
            _deadline = EditorApplication.timeSinceStartup + TimeoutSeconds;
            _listRequest = Client.List(true);
            EditorApplication.update -= PollPackages;
            EditorApplication.update += PollPackages;
            Debug.Log("Etheria: comprobando dependencias antes de instalar com.cqf.urpvolumetricfog.");
        }

        private static void PollPackages()
        {
            if (EditorApplication.timeSinceStartup > _deadline)
            {
                EditorApplication.update -= PollPackages;
                Debug.LogError("Etheria: timeout esperando la lista del Package Manager.");
                return;
            }
            if (_listRequest == null || !_listRequest.IsCompleted) return;
            EditorApplication.update -= PollPackages;
            if (_listRequest.Status != StatusCode.Success)
            {
                Debug.LogError("Etheria: no se pudieron leer los paquetes instalados: " + _listRequest.Error?.message);
                return;
            }
            var existing = _listRequest.Result?.FirstOrDefault(package => package.name == PackageName);
            if (existing != null)
            {
                Debug.Log("Etheria: " + PackageName + " ya está instalado (" + existing.version + ").");
                return;
            }

            _addRequest = Client.Add(PackageGitUrl);
            _deadline = EditorApplication.timeSinceStartup + TimeoutSeconds;
            EditorApplication.update += PollInstall;
            Debug.Log("Etheria: instalando paquete MIT desde " + PackageGitUrl);
        }

        private static void PollInstall()
        {
            if (EditorApplication.timeSinceStartup > _deadline)
            {
                EditorApplication.update -= PollInstall;
                Debug.LogError("Etheria: timeout esperando la resolución de URP Volumetric Fog.");
                return;
            }
            if (_addRequest == null || !_addRequest.IsCompleted) return;
            EditorApplication.update -= PollInstall;
            if (_addRequest.Status == StatusCode.Success)
                Debug.Log("Etheria: paquete de volumetría instalado y resuelto: " + _addRequest.Result?.name + "@" + _addRequest.Result?.version + ".");
            else
                Debug.LogError("Etheria: falló la instalación de URP Volumetric Fog: " + _addRequest.Error?.message);
        }
    }
}
#endif
