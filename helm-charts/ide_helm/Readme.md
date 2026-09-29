1) Added ImagePullSecrets globally which will pull image from UnifyAI private registry.
2) Singleuser Component:
   - Added custom IDE image.
   - Added acr-secret inside pullsecrets field.
   - Added Initcontainer section
   - Added extravolume and extravolume mounts inside storage section.
   - Added extra env parameters:
     - JUPYTERHUB_SINGLEUSER_APP
     - MLFLOW_S3_ENDPOINT_URL
     - AWS_ACCESS_KEY_ID
     - AWS_SECRET_ACCESS_KEY
     - LIBRARIES
4) Proxy Component:
   - Https enable then added ssl key & ssl cert contents.  
5) Disable Cull component which is used to delete pod due to inactivity.
6) Hub Component: 
   - Added Custom users which will be used to login jupyterhub.