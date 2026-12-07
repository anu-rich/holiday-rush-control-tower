"""Holiday Rush Control Tower in Streamlit: Sam's supplier call and the IRIS BI dashboards, read from
InterSystems IRIS BI through its REST API (InterSystems Ideas DPI-I-710, "Run IRIS BI from Streamlit").

    streamlit run app.py        (the Docker Compose service "streamlit" does this on port 8501)
"""
import streamlit as st

import hrctapi

st.set_page_config(page_title='Supplier call · Holiday Rush Control Tower', layout='wide')
page = st.navigation([
    st.Page('pages/supplier_call.py', title='Supplier call', default=True),
    st.Page('pages/dashboards.py', title='IRIS BI dashboards', url_path='dashboards'),
])
with st.sidebar:
    st.markdown("**Holiday Rush Control Tower**  \n[Sam's page](%s/hrct/ui/) · [How it is computed](%s/hrct/ui/how.html)"
                % (hrctapi.PAGE_URL, hrctapi.PAGE_URL))
    st.caption('This Streamlit app reads IRIS BI cubes, pivot tables, KPIs and dashboards through the IRIS BI REST API '
               '(InterSystems Ideas DPI-I-710). It signs in to IRIS as %s and listens on this computer only.' % hrctapi.USER)
page.run()
