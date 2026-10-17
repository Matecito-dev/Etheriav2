Shader "Etheria/WorldMap/VertexColor"
{
    SubShader
    {
        Tags { "RenderType"="Opaque" "Queue"="Geometry" }
        Pass
        {
            Cull Back
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "UnityCG.cginc"

            struct appdata { float4 vertex : POSITION; float4 color : COLOR; float3 normal : NORMAL; };
            struct v2f { float4 position : SV_POSITION; fixed4 color : COLOR; };
            v2f vert(appdata input)
            {
                v2f output;
                output.position = UnityObjectToClipPos(input.vertex);
                float3 normal = UnityObjectToWorldNormal(input.normal);
                float3 lightDir = normalize(_WorldSpaceLightPos0.xyz);
                float diffuse = max(0.0, dot(normal, lightDir));
                output.color = input.color * (0.68 + diffuse * 0.32);
                return output;
            }
            fixed4 frag(v2f input) : SV_Target { return input.color; }
            ENDCG
        }
    }
    Fallback "Unlit/Color"
}
